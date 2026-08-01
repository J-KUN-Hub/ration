namespace Ration.Windows.Core;

public enum AlertKind
{
    Reset,
    Exhausted,
}

/// <summary>The reset instant, kind, and stable window key form identity; translated labels do not.</summary>
public sealed record AlertEvent(
    Provider Provider,
    string WindowKey,
    string Label,
    DateTimeOffset ResetsAt,
    bool IsEstimate,
    AlertKind Kind = AlertKind.Reset,
    DateTimeOffset? DeliveryAt = null)
{
    public static readonly TimeSpan MinimumLeadTime = TimeSpan.FromSeconds(60);

    public DateTimeOffset DueAt => DeliveryAt ?? ResetsAt;

    public string Id => Kind == AlertKind.Reset
        ? $"{Provider.StableId()}.{WindowKey}.{EpochSeconds(ResetsAt)}"
        : $"{Provider.StableId()}.exhausted.{WindowKey}.{EpochSeconds(ResetsAt)}";

    public string Title => Kind switch
    {
        AlertKind.Reset => IsEstimate
            ? $"{Provider.ShortName()} {Label} 예상 초기화 시각 도달"
            : $"{Provider.ShortName()} {Label} 초기화",
        AlertKind.Exhausted => $"{Provider.ShortName()} {Label} 사용량 소진",
        _ => throw new ArgumentOutOfRangeException(),
    };

    public string Body => Kind switch
    {
        AlertKind.Reset => IsEstimate
            ? "추정한 초기화 시각이 지났습니다. 실제 사용 가능량은 사용률 하락이 기록될 때 확인됩니다."
            : "사용 가능량이 새로 열렸습니다.",
        AlertKind.Exhausted => "사용 가능량이 0%입니다.",
        _ => throw new ArgumentOutOfRangeException(),
    };

    public static IReadOnlyList<AlertEvent> Events(IEnumerable<ProviderUsage> usages) =>
        Events(usages, DateTimeOffset.Now);

    public static IReadOnlyList<AlertEvent> Events(
        IEnumerable<ProviderUsage> usages,
        DateTimeOffset now) =>
        Build(usages, now, MinimumLeadTime);

    /// <summary>All future and immediate events, including reset events inside the minimum lead time.</summary>
    public static IReadOnlyList<AlertEvent> UpcomingEvents(
        IEnumerable<ProviderUsage> usages,
        DateTimeOffset now) =>
        Build(usages, now, TimeSpan.Zero);

    private static IReadOnlyList<AlertEvent> Build(
        IEnumerable<ProviderUsage> usages,
        DateTimeOffset now,
        TimeSpan minimumLeadTime)
    {
        ArgumentNullException.ThrowIfNull(usages);

        HashSet<string> seen = new(StringComparer.Ordinal);
        List<AlertEvent> events = [];
        foreach (ProviderUsage usage in usages)
        {
            foreach (UsageWindow window in usage.Windows)
            {
                if (!window.Kind.IsSchedulable
                    || window.ResetsAt is not DateTimeOffset reset)
                {
                    continue;
                }

                if (reset - now > minimumLeadTime)
                {
                    AlertEvent alertEvent = new(
                        usage.Provider,
                        window.Kind.AlertKey,
                        window.Label,
                        reset,
                        window.ResetIsEstimate);
                    if (seen.Add(alertEvent.Id))
                    {
                        events.Add(alertEvent);
                    }
                }

                // An elapsed Claude estimate is awaiting confirmation, not a
                // trustworthy current 0% reading. Stale provider files are also
                // excluded so an old 100% sample cannot create a false alert.
                if (!usage.IsStale(now) && window.DisplayRemainingPercent is 0d)
                {
                    AlertEvent alertEvent = new(
                        usage.Provider,
                        window.Kind.AlertKey,
                        window.Label,
                        reset,
                        window.ResetIsEstimate,
                        AlertKind.Exhausted,
                        now);
                    if (seen.Add(alertEvent.Id))
                    {
                        events.Add(alertEvent);
                    }
                }
            }
        }

        events.Sort(static (left, right) => left.DueAt.CompareTo(right.DueAt));
        return events;
    }

    public static IReadOnlyList<AlertEvent> Select(
        IEnumerable<ProviderUsage> usages,
        DateTimeOffset now) => Events(usages, now);

    private static long EpochSeconds(DateTimeOffset date) =>
        (long)(date.ToUniversalTime() - DateTimeOffset.UnixEpoch).TotalSeconds;
}
