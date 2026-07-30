using System.Globalization;

namespace Ration.Windows.Core;

public enum Provider
{
    Codex,
    Claude,
}

public static class ProviderExtensions
{
    public static string StableId(this Provider provider) => provider switch
    {
        Provider.Codex => "codex",
        Provider.Claude => "claude",
        _ => throw new ArgumentOutOfRangeException(nameof(provider)),
    };

    public static string Title(this Provider provider) => provider switch
    {
        Provider.Codex => "Codex",
        Provider.Claude => "Claude Code",
        _ => throw new ArgumentOutOfRangeException(nameof(provider)),
    };

    public static string ShortName(this Provider provider) => provider switch
    {
        Provider.Codex => "Codex",
        Provider.Claude => "Claude",
        _ => throw new ArgumentOutOfRangeException(nameof(provider)),
    };

    public static string Badge(this Provider provider) => provider switch
    {
        Provider.Codex => "Cx",
        Provider.Claude => "Cl",
        _ => throw new ArgumentOutOfRangeException(nameof(provider)),
    };
}

/// <summary>A quota window is identified by its duration or provider name, never by its translated label.</summary>
public sealed record WindowKind
{
    private WindowKind(int? minutesValue, string? name)
    {
        MinutesValue = minutesValue;
        Name = name;
    }

    public int? MinutesValue { get; }

    public string? Name { get; }

    public static WindowKind Minutes(int minutes) => new(minutes, null);

    public static WindowKind Named(string name) => new(null, name ?? throw new ArgumentNullException(nameof(name)));

    public string Label
    {
        get
        {
            if (MinutesValue is not int minutes)
            {
                return Name!;
            }

            return minutes switch
            {
                10_080 => "주간 한도",
                1_440 => "일간 한도",
                300 => "5시간 한도",
                < 60 => $"{minutes}분 한도",
                < 1_440 => UnitLabel(minutes / 60d, "시간"),
                _ => UnitLabel(minutes / 1_440d, "일"),
            };
        }
    }

    public string AlertKey => MinutesValue is int minutes
        ? $"m{minutes}"
        : $"n{Name!.ToLowerInvariant()}";

    public bool IsSchedulable => MinutesValue.HasValue;

    private static string UnitLabel(double value, string unit)
    {
        if (value == Math.Round(value))
        {
            return $"{(int)value}{unit} 한도";
        }

        return string.Create(CultureInfo.InvariantCulture, $"{value:0.0}{unit} 한도");
    }
}

public sealed record UsageWindow(
    WindowKind Kind,
    double UsedPercent,
    DateTimeOffset? ResetsAt = null,
    bool ResetIsEstimate = false,
    bool AwaitingResetConfirmation = false)
{
    public string Label => Kind.Label;

    public double RemainingPercent => Math.Min(100d, Math.Max(0d, 100d - UsedPercent));

    public double? DisplayRemainingPercent => AwaitingResetConfirmation ? null : RemainingPercent;
}

public sealed record ProviderUsage
{
    public static readonly TimeSpan StaleAfter = TimeSpan.FromMinutes(15);

    public ProviderUsage(
        Provider provider,
        IEnumerable<UsageWindow>? windows = null,
        string? detectedPlan = null,
        string? creditBalance = null,
        DateTimeOffset? sampledAt = null,
        string? error = null,
        bool sourceExists = true)
    {
        Provider = provider;
        Windows = windows?.ToArray() ?? Array.Empty<UsageWindow>();
        DetectedPlan = detectedPlan;
        CreditBalance = creditBalance;
        SampledAt = sampledAt;
        Error = error;
        SourceExists = sourceExists;
    }

    public Provider Provider { get; init; }

    public IReadOnlyList<UsageWindow> Windows { get; init; }

    public string? DetectedPlan { get; init; }

    public string? CreditBalance { get; init; }

    public DateTimeOffset? SampledAt { get; init; }

    public string? Error { get; init; }

    public bool SourceExists { get; init; }

    public double? RemainingPercent
    {
        get
        {
            if (Windows.Count == 0)
            {
                return null;
            }

            double? minimum = null;
            foreach (UsageWindow window in Windows)
            {
                if (window.DisplayRemainingPercent is not double remaining)
                {
                    return null;
                }

                minimum = minimum is null ? remaining : Math.Min(minimum.Value, remaining);
            }

            return minimum;
        }
    }

    /// <summary>Elapsed Claude estimates become unknown until a real counter drop confirms rollover.</summary>
    public ProviderUsage ReconcileElapsedEstimatedResets(DateTimeOffset now)
    {
        if (Provider != Provider.Claude)
        {
            return this;
        }

        UsageWindow[] reconciled = Windows
            .Select(window => window with
            {
                AwaitingResetConfirmation = window.ResetIsEstimate
                    && window.ResetsAt is DateTimeOffset reset
                    && reset <= now,
            })
            .ToArray();
        return this with { Windows = reconciled };
    }

    public ProviderUsage ReconcileElapsedEstimatedResets() =>
        ReconcileElapsedEstimatedResets(DateTimeOffset.Now);

    public bool IsStale(DateTimeOffset now) =>
        SampledAt is not DateTimeOffset sampledAt || now - sampledAt > StaleAfter;

    public bool IsStale() => IsStale(DateTimeOffset.Now);
}

public static class Sanity
{
    public static readonly TimeSpan ResetHorizon = TimeSpan.FromDays(40);
    public static readonly TimeSpan ResetBackstop = TimeSpan.FromDays(-1);

    public static double? Percent(double? value)
    {
        if (value is not double candidate
            || !double.IsFinite(candidate)
            || candidate < -0.5d
            || candidate > 100.5d)
        {
            return null;
        }

        return Math.Min(100d, Math.Max(0d, candidate));
    }

    public static int? Minutes(double? value)
    {
        if (value is not double candidate
            || !double.IsFinite(candidate)
            || candidate < 1d
            || candidate > 366d * 1_440d)
        {
            return null;
        }

        return (int)Math.Round(candidate, MidpointRounding.AwayFromZero);
    }

    public static DateTimeOffset? Reset(double? epochSeconds, DateTimeOffset now)
    {
        if (epochSeconds is not double value || !double.IsFinite(value) || value <= 0d)
        {
            return null;
        }

        DateTimeOffset date;
        try
        {
            date = DateTimeOffset.UnixEpoch.AddSeconds(value);
        }
        catch (ArgumentOutOfRangeException)
        {
            return null;
        }

        TimeSpan delta = date - now;
        return delta > ResetBackstop && delta < ResetHorizon ? date : null;
    }

    public static DateTimeOffset? Reset(double? epochSeconds) =>
        Reset(epochSeconds, DateTimeOffset.Now);
}

public sealed record PlanChoice
{
    private enum ChoiceKind
    {
        Auto,
        Hidden,
        Explicit,
    }

    private PlanChoice(ChoiceKind kind, string? explicitName)
    {
        Kind = kind;
        ExplicitName = explicitName;
    }

    private ChoiceKind Kind { get; }

    public string? ExplicitName { get; }

    public static PlanChoice Auto { get; } = new(ChoiceKind.Auto, null);

    public static PlanChoice Hidden { get; } = new(ChoiceKind.Hidden, null);

    public static PlanChoice Explicit(string name) =>
        new(ChoiceKind.Explicit, name ?? throw new ArgumentNullException(nameof(name)));

    public string StoredValue => Kind switch
    {
        ChoiceKind.Auto => string.Empty,
        ChoiceKind.Hidden => "none",
        ChoiceKind.Explicit => ExplicitName!,
        _ => throw new InvalidOperationException(),
    };

    public static PlanChoice FromStored(string stored) => stored switch
    {
        "" => Auto,
        "none" => Hidden,
        _ => Explicit(stored),
    };

    public string? Resolve(string? detected) => Kind switch
    {
        ChoiceKind.Auto => detected,
        ChoiceKind.Hidden => null,
        ChoiceKind.Explicit => ExplicitName,
        _ => throw new InvalidOperationException(),
    };
}

public static class PlanNames
{
    public static string? CodexPlanName(string? slug) => slug switch
    {
        "plus" => "Plus",
        "pro" => "Pro",
        "business" => "Business",
        "free" => "Free",
        _ => null,
    };
}

public enum ProviderVisibility
{
    Auto,
    Shown,
    Hidden,
}

public static class ProviderVisibilityExtensions
{
    public static string Id(this ProviderVisibility visibility) => visibility switch
    {
        ProviderVisibility.Auto => "auto",
        ProviderVisibility.Shown => "shown",
        ProviderVisibility.Hidden => "hidden",
        _ => throw new ArgumentOutOfRangeException(nameof(visibility)),
    };

    public static string Label(this ProviderVisibility visibility) => visibility switch
    {
        ProviderVisibility.Auto => "자동 (설치된 경우 표시)",
        ProviderVisibility.Shown => "항상 표시",
        ProviderVisibility.Hidden => "숨김",
        _ => throw new ArgumentOutOfRangeException(nameof(visibility)),
    };

    public static bool IsVisible(this ProviderVisibility visibility, bool sourceExists) => visibility switch
    {
        ProviderVisibility.Auto => sourceExists,
        ProviderVisibility.Shown => true,
        ProviderVisibility.Hidden => false,
        _ => throw new ArgumentOutOfRangeException(nameof(visibility)),
    };
}

public enum IconSource
{
    Auto,
    Codex,
    Claude,
}

public static class IconSourceExtensions
{
    public static string Id(this IconSource source) => source switch
    {
        IconSource.Auto => "auto",
        IconSource.Codex => "codex",
        IconSource.Claude => "claude",
        _ => throw new ArgumentOutOfRangeException(nameof(source)),
    };

    public static string Label(this IconSource source) => source switch
    {
        IconSource.Auto => "자동 (가장 빡빡한 창)",
        IconSource.Codex => "Codex",
        IconSource.Claude => "Claude Code",
        _ => throw new ArgumentOutOfRangeException(nameof(source)),
    };

    public static Provider? Provider(this IconSource source) => source switch
    {
        IconSource.Auto => null,
        IconSource.Codex => Core.Provider.Codex,
        IconSource.Claude => Core.Provider.Claude,
        _ => throw new ArgumentOutOfRangeException(nameof(source)),
    };
}

public static class ThemeIds
{
    public const string Original = "original";
    public const string Reliquary = "reliquary";
    public const string Halo = "halo";
    public const string Terminal = "terminal";
    public const string Tide = "tide";

    public static IReadOnlyList<string> All { get; } =
        Array.AsReadOnly([Original, Reliquary, Halo, Terminal, Tide]);
}

public enum WidgetTheme
{
    Original,
    Reliquary,
    Halo,
    Terminal,
    Tide,
}

public static class WidgetThemeExtensions
{
    public static string Id(this WidgetTheme theme) => theme switch
    {
        WidgetTheme.Original => ThemeIds.Original,
        WidgetTheme.Reliquary => ThemeIds.Reliquary,
        WidgetTheme.Halo => ThemeIds.Halo,
        WidgetTheme.Terminal => ThemeIds.Terminal,
        WidgetTheme.Tide => ThemeIds.Tide,
        _ => throw new ArgumentOutOfRangeException(nameof(theme)),
    };

    public static string Label(this WidgetTheme theme) => theme.Id().ToUpperInvariant();

    public static string Summary(this WidgetTheme theme) => theme switch
    {
        WidgetTheme.Original => "가로 미터 목록",
        WidgetTheme.Reliquary => "어두운 장식 카드와 액체 용기",
        WidgetTheme.Halo => "밝은 카드와 링 미터",
        WidgetTheme.Terminal => "모노스페이스 콘솔 블록 바",
        WidgetTheme.Tide => "아래에서 차오르는 세로 저수조",
        _ => throw new ArgumentOutOfRangeException(nameof(theme)),
    };

    public static bool TryFromId(string? id, out WidgetTheme theme)
    {
        switch (id)
        {
            case ThemeIds.Original:
                theme = WidgetTheme.Original;
                return true;
            case ThemeIds.Reliquary:
                theme = WidgetTheme.Reliquary;
                return true;
            case ThemeIds.Halo:
                theme = WidgetTheme.Halo;
                return true;
            case ThemeIds.Terminal:
                theme = WidgetTheme.Terminal;
                return true;
            case ThemeIds.Tide:
                theme = WidgetTheme.Tide;
                return true;
            default:
                theme = WidgetTheme.Original;
                return false;
        }
    }
}

public enum Pressure
{
    Plenty,
    Caution,
    Low,
}

public static class PressureExtensions
{
    public static Pressure FromRemaining(double remaining) => remaining switch
    {
        < 15d => Pressure.Low,
        < 40d => Pressure.Caution,
        _ => Pressure.Plenty,
    };

    public static Pressure ToPressure(this double remaining) => FromRemaining(remaining);

    public static string Word(this Pressure pressure) => pressure switch
    {
        Pressure.Plenty => "여유",
        Pressure.Caution => "주의",
        Pressure.Low => "부족",
        _ => throw new ArgumentOutOfRangeException(nameof(pressure)),
    };
}
