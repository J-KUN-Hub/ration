using System.Text.Json;

namespace Ration.Windows.Core;

public sealed class CodexUsageSource : IUsageSource
{
    public static readonly TimeSpan RecencyWindow = TimeSpan.FromDays(14);
    public const int CandidateLimit = 12;

    private readonly WindowsProviderPathResolver? _pathResolver;
    private readonly IReadOnlyList<string>? _sessionRoots;

    public CodexUsageSource()
        : this(new WindowsProviderPathResolver())
    {
    }

    public CodexUsageSource(WindowsProviderPathResolver pathResolver)
    {
        _pathResolver = pathResolver ?? throw new ArgumentNullException(nameof(pathResolver));
    }

    public CodexUsageSource(string sessionRoot)
        : this([sessionRoot])
    {
    }

    public CodexUsageSource(IEnumerable<string> sessionRoots)
    {
        ArgumentNullException.ThrowIfNull(sessionRoots);
        _sessionRoots = sessionRoots.ToArray();
    }

    public bool SourceExists => CurrentRoots().Any(Directory.Exists);

    public SourceReadResult? Read() => Read(DateTimeOffset.Now, null);

    public SourceReadResult? Read(DateTimeOffset now) => Read(now, null);

    public SourceReadResult? Read(DateTimeOffset now, SourceFingerprint? unchangedSince)
    {
        bool installed = SourceExists;
        IReadOnlyList<Candidate> candidates = installed ? RecentSessions(now) : Array.Empty<Candidate>();
        if (candidates.Count == 0)
        {
            string message = installed
                ? $"최근 {(int)RecencyWindow.TotalDays}일 Codex 세션 없음"
                : "Codex 사용 기록 없음";
            return new SourceReadResult(
                new ProviderUsage(
                    Provider.Codex,
                    error: message,
                    sourceExists: installed),
                null);
        }

        if (unchangedSince is not null && candidates[0].Fingerprint == unchangedSince)
        {
            return null;
        }

        foreach (Candidate candidate in candidates)
        {
            string? line = TailReader.LastLineContaining(
                "rate_limits",
                candidate.Path,
                acceptLine: IsRateLimitRecord);
            if (line is null)
            {
                continue;
            }

            ProviderUsage usage = Parse(line, now) with
            {
                SampledAt = candidate.Fingerprint.ModifiedAt,
            };
            return new SourceReadResult(usage, candidate.Fingerprint);
        }

        return new SourceReadResult(
            new ProviderUsage(Provider.Codex, error: "최근 세션에 한도 정보 없음"),
            candidates[0].Fingerprint);
    }

    private static bool IsRateLimitRecord(string line)
    {
        try
        {
            using JsonDocument document = JsonDocument.Parse(line);
            JsonElement root = document.RootElement;
            return root.ValueKind == JsonValueKind.Object
                && root.TryGetProperty("payload", out JsonElement payload)
                && payload.ValueKind == JsonValueKind.Object
                && payload.TryGetProperty("rate_limits", out JsonElement limits)
                && limits.ValueKind == JsonValueKind.Object;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    public ProviderUsage Parse(string line, DateTimeOffset now)
    {
        if (line is null)
        {
            throw new ArgumentNullException(nameof(line));
        }

        try
        {
            using JsonDocument document = JsonDocument.Parse(line);
            JsonElement root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object
                || !root.TryGetProperty("payload", out JsonElement payload)
                || payload.ValueKind != JsonValueKind.Object
                || !payload.TryGetProperty("rate_limits", out JsonElement limits)
                || limits.ValueKind != JsonValueKind.Object)
            {
                return ParseFailure();
            }

            string? detectedPlan = null;
            if (limits.TryGetProperty("plan_type", out JsonElement planType)
                && planType.ValueKind == JsonValueKind.String)
            {
                detectedPlan = PlanNames.CodexPlanName(planType.GetString());
            }

            string? creditBalance = ReadCredits(limits);
            List<UsageWindow> windows = [];
            foreach (string key in new[] { "primary", "secondary", "individual_limit" })
            {
                if (!limits.TryGetProperty(key, out JsonElement window)
                    || window.ValueKind != JsonValueKind.Object
                    || !window.TryGetProperty("used_percent", out JsonElement percentElement)
                    || percentElement.ValueKind != JsonValueKind.Number)
                {
                    continue;
                }

                double rawPercent = percentElement.TryGetDouble(out double parsedPercent)
                    ? parsedPercent
                    : double.NaN;
                if (Sanity.Percent(rawPercent) is not double percent)
                {
                    return new ProviderUsage(Provider.Codex, error: "Codex가 비정상 사용량 값을 보고함");
                }

                WindowKind kind;
                double? rawMinutes = ReadNumber(window, "window_minutes");
                if (Sanity.Minutes(rawMinutes) is int minutes)
                {
                    kind = WindowKind.Minutes(minutes);
                }
                else if (window.TryGetProperty("window_name", out JsonElement nameElement)
                         && nameElement.ValueKind == JsonValueKind.String
                         && nameElement.GetString() is string name
                         && name.Length > 0)
                {
                    kind = WindowKind.Named(name);
                }
                else
                {
                    kind = WindowKind.Named("기타 한도");
                }

                DateTimeOffset? reset = Sanity.Reset(ReadNumber(window, "resets_at"), now);
                windows.Add(new UsageWindow(kind, percent, reset));
            }

            return new ProviderUsage(
                Provider.Codex,
                windows,
                detectedPlan,
                creditBalance,
                error: windows.Count == 0 ? "Codex가 보고한 한도 없음" : null);
        }
        catch (JsonException)
        {
            return ParseFailure();
        }
    }

    public ProviderUsage Parse(string line) => Parse(line, DateTimeOffset.Now);

    public static ProviderUsage ParseLine(string line, DateTimeOffset now) =>
        new CodexUsageSource(Array.Empty<string>()).Parse(line, now);

    private IReadOnlyList<Candidate> RecentSessions(DateTimeOffset now)
    {
        List<Candidate> found = [];
        foreach (string root in CurrentRoots())
        {
            Discover(root, now, found);
        }

        return found
            .OrderByDescending(candidate => candidate.Fingerprint.ModifiedAt)
            .ThenBy(candidate => candidate.Path, StringComparer.Ordinal)
            .Take(CandidateLimit)
            .ToArray();
    }

    private static void Discover(string root, DateTimeOffset now, List<Candidate> found)
    {
        if (!Directory.Exists(root))
        {
            return;
        }

        Stack<string> pending = new();
        pending.Push(root);
        while (pending.Count > 0)
        {
            string directory = pending.Pop();
            string[] entries;
            try
            {
                entries = Directory.GetFileSystemEntries(directory);
            }
            catch (Exception exception) when (exception is IOException
                                              or UnauthorizedAccessException
                                              or System.Security.SecurityException
                                              or ArgumentException)
            {
                continue;
            }

            foreach (string entry in entries)
            {
                FileAttributes attributes;
                try
                {
                    attributes = File.GetAttributes(entry);
                }
                catch (Exception exception) when (exception is IOException
                                                  or UnauthorizedAccessException
                                                  or System.Security.SecurityException
                                                  or ArgumentException)
                {
                    continue;
                }

                if (IsHidden(entry, attributes) || (attributes & FileAttributes.ReparsePoint) != 0)
                {
                    continue;
                }

                if ((attributes & FileAttributes.Directory) != 0)
                {
                    pending.Push(entry);
                    continue;
                }

                if (!string.Equals(Path.GetExtension(entry), ".jsonl", StringComparison.Ordinal))
                {
                    continue;
                }

                try
                {
                    FileInfo info = new(entry);
                    if (!info.Exists)
                    {
                        continue;
                    }

                    DateTimeOffset modified = new(info.LastWriteTimeUtc);
                    if (now - modified > RecencyWindow)
                    {
                        continue;
                    }

                    SourceFingerprint fingerprint = new(entry, modified, info.Length);
                    found.Add(new Candidate(entry, fingerprint));
                }
                catch (Exception exception) when (exception is IOException
                                                  or UnauthorizedAccessException
                                                  or System.Security.SecurityException
                                                  or ArgumentException)
                {
                    // A file can disappear while an active session is being rotated.
                }
            }
        }
    }

    private IReadOnlyList<string> CurrentRoots()
    {
        IEnumerable<string> roots = _sessionRoots ?? _pathResolver!.ResolveCodexSessionRoots();
        return roots
            .Where(path => !string.IsNullOrWhiteSpace(path))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }

    private static bool IsHidden(string path, FileAttributes attributes) =>
        Path.GetFileName(path).StartsWith(".", StringComparison.Ordinal)
        || (attributes & FileAttributes.Hidden) != 0;

    private static string? ReadCredits(JsonElement limits)
    {
        if (!limits.TryGetProperty("credits", out JsonElement credits)
            || credits.ValueKind != JsonValueKind.Object)
        {
            return null;
        }

        if (credits.TryGetProperty("unlimited", out JsonElement unlimited)
            && unlimited.ValueKind == JsonValueKind.True)
        {
            return "무제한";
        }

        if (credits.TryGetProperty("balance", out JsonElement balance)
            && balance.ValueKind == JsonValueKind.String
            && balance.GetString() is string value
            && value.Length > 0)
        {
            return value;
        }

        return null;
    }

    private static double? ReadNumber(JsonElement parent, string propertyName)
    {
        if (!parent.TryGetProperty(propertyName, out JsonElement element)
            || element.ValueKind != JsonValueKind.Number)
        {
            return null;
        }

        return element.TryGetDouble(out double value) ? value : double.NaN;
    }

    private static ProviderUsage ParseFailure() =>
        new(Provider.Codex, error: "Codex 사용량 파싱 실패");

    private sealed record Candidate(string Path, SourceFingerprint Fingerprint);
}
