namespace Ration.Windows.Core;

public sealed class WindowsProviderPathResolver
{
    public const string ClaudeHistoryFileName = "plan-usage-history.json";

    private readonly Func<string, string?> _getEnvironmentVariable;

    public WindowsProviderPathResolver(Func<string, string?>? getEnvironmentVariable = null)
    {
        _getEnvironmentVariable = getEnvironmentVariable ?? Environment.GetEnvironmentVariable;
    }

    public IReadOnlyList<string> GetCodexHomeCandidates()
    {
        List<string> homes = [];
        string? configured = _getEnvironmentVariable("CODEX_HOME");
        if (!string.IsNullOrWhiteSpace(configured))
        {
            foreach (string value in configured.Split([';', ','], StringSplitOptions.RemoveEmptyEntries))
            {
                AddCandidate(homes, value);
            }
        }

        if (homes.Count == 0 && _getEnvironmentVariable("USERPROFILE") is string profile)
        {
            AddCombinedCandidate(homes, profile, ".codex");
        }

        return Distinct(homes);
    }

    public IReadOnlyList<string> GetCodexSessionRootCandidates()
    {
        List<string> candidates = [];
        foreach (string home in GetCodexHomeCandidates())
        {
            AddCombinedCandidate(candidates, home, "sessions");
            AddCombinedCandidate(candidates, home, "archived_sessions");
        }

        return Distinct(candidates);
    }

    public IReadOnlyList<string> ResolveCodexSessionRoots() =>
        GetCodexSessionRootCandidates().Where(Directory.Exists).ToArray();

    /// <summary>Returns configured paths plus the unexpanded package wildcard for diagnostics.</summary>
    public IReadOnlyList<string> GetClaudeHistoryCandidatePatterns()
    {
        List<string> candidates = [];
        AddCandidate(candidates, _getEnvironmentVariable("RATION_CLAUDE_HISTORY"));

        if (_getEnvironmentVariable("APPDATA") is string appData)
        {
            AddCombinedCandidate(candidates, appData, "Claude", ClaudeHistoryFileName);
            AddCombinedCandidate(candidates, appData, "Claude-3p", ClaudeHistoryFileName);
        }

        if (_getEnvironmentVariable("LOCALAPPDATA") is string localAppData)
        {
            AddCombinedCandidate(candidates, localAppData, "Claude", ClaudeHistoryFileName);
            AddCombinedCandidate(
                candidates,
                localAppData,
                "Packages",
                "Claude_*",
                "LocalCache",
                "Roaming",
                "Claude",
                ClaudeHistoryFileName);
        }

        return Distinct(candidates);
    }

    public IReadOnlyList<string> GetClaudeHistoryCandidates()
    {
        List<string> candidates = [];
        AddCandidate(candidates, _getEnvironmentVariable("RATION_CLAUDE_HISTORY"));

        if (_getEnvironmentVariable("APPDATA") is string appData)
        {
            AddCombinedCandidate(candidates, appData, "Claude", ClaudeHistoryFileName);
            AddCombinedCandidate(candidates, appData, "Claude-3p", ClaudeHistoryFileName);
        }

        if (_getEnvironmentVariable("LOCALAPPDATA") is string localAppData)
        {
            AddCombinedCandidate(candidates, localAppData, "Claude", ClaudeHistoryFileName);
            AddPackageCandidates(candidates, localAppData);
        }

        return Distinct(candidates);
    }

    public string? ResolveClaudeHistoryPath()
    {
        foreach (string candidate in GetClaudeHistoryCandidates())
        {
            if (File.Exists(candidate))
            {
                return candidate;
            }
        }

        return null;
    }

    private static void AddPackageCandidates(List<string> candidates, string localAppData)
    {
        string packages;
        try
        {
            packages = Path.Combine(Clean(localAppData), "Packages");
        }
        catch (ArgumentException)
        {
            return;
        }

        string[] directories;
        try
        {
            directories = Directory.GetDirectories(packages);
        }
        catch (Exception exception) when (exception is IOException
                                          or UnauthorizedAccessException
                                          or System.Security.SecurityException
                                          or ArgumentException)
        {
            return;
        }

        foreach (string directory in directories
                     .Where(path => Path.GetFileName(path).StartsWith("Claude_", StringComparison.OrdinalIgnoreCase))
                     .OrderBy(path => path, StringComparer.OrdinalIgnoreCase))
        {
            AddCombinedCandidate(
                candidates,
                directory,
                "LocalCache",
                "Roaming",
                "Claude",
                ClaudeHistoryFileName);
        }
    }

    private static void AddCombinedCandidate(List<string> candidates, params string[] parts)
    {
        try
        {
            AddCandidate(candidates, Path.Combine(parts.Select(Clean).ToArray()));
        }
        catch (ArgumentException)
        {
            // Invalid environment values are diagnostics, not fatal source failures.
        }
    }

    private static void AddCandidate(List<string> candidates, string? candidate)
    {
        if (!string.IsNullOrWhiteSpace(candidate))
        {
            candidates.Add(Clean(candidate));
        }
    }

    private static string Clean(string value)
    {
        string cleaned = value.Trim();
        if (cleaned.Length >= 2
            && ((cleaned[0] == '"' && cleaned[^1] == '"')
                || (cleaned[0] == '\'' && cleaned[^1] == '\'')))
        {
            cleaned = cleaned[1..^1].Trim();
        }

        return Path.TrimEndingDirectorySeparator(cleaned);
    }

    private static IReadOnlyList<string> Distinct(IEnumerable<string> paths)
    {
        HashSet<string> seen = new(StringComparer.OrdinalIgnoreCase);
        List<string> result = [];
        foreach (string path in paths)
        {
            if (path.Length > 0 && seen.Add(path))
            {
                result.Add(path);
            }
        }

        return result;
    }
}
