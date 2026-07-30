namespace Ration.Windows.Core;

/// <summary>The reset instant and stable window key form identity; translated labels do not.</summary>
public sealed record AlertEvent(
    Provider Provider,
    string WindowKey,
    string Label,
    DateTimeOffset ResetsAt,
    bool IsEstimate)
{
    public static readonly TimeSpan MinimumLeadTime = TimeSpan.FromSeconds(60);

    public string Id => $"{Provider.StableId()}.{WindowKey}.{EpochSeconds(ResetsAt)}";

    public string Title => IsEstimate
        ? $"{Provider.ShortName()} {Label} 예상 초기화 시각 도달"
        : $"{Provider.ShortName()} {Label} 초기화";

    public string Body => IsEstimate
        ? "추정한 초기화 시각이 지났습니다. 실제 사용 가능량은 사용률 하락이 기록될 때 확인됩니다."
        : "사용 가능량이 새로 열렸습니다.";

    public static IReadOnlyList<AlertEvent> Events(IEnumerable<ProviderUsage> usages) =>
        Events(usages, DateTimeOffset.Now);

    public static IReadOnlyList<AlertEvent> Events(
        IEnumerable<ProviderUsage> usages,
        DateTimeOffset now) =>
        Build(usages, now, MinimumLeadTime);

    /// <summary>All future events, including already-armed events inside the minimum lead time.</summary>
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
                    || window.ResetsAt is not DateTimeOffset reset
                    || reset - now <= minimumLeadTime)
                {
                    continue;
                }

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
        }

        events.Sort(static (left, right) => left.ResetsAt.CompareTo(right.ResetsAt));
        return events;
    }

    public static IReadOnlyList<AlertEvent> Select(
        IEnumerable<ProviderUsage> usages,
        DateTimeOffset now) => Events(usages, now);

    private static long EpochSeconds(DateTimeOffset date) =>
        (long)(date.ToUniversalTime() - DateTimeOffset.UnixEpoch).TotalSeconds;
}
