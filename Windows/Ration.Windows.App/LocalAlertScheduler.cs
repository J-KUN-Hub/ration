using Ration.Windows.Core;

namespace Ration.Windows.App;

public sealed class LocalAlertScheduler : IDisposable
{
    private sealed record ScheduledAlert(
        AlertEvent Event,
        System.Threading.Timer Timer,
        long Token);

    private readonly object _lock = new();
    private readonly Action<string, string> _notify;
    private readonly Dictionary<string, ScheduledAlert> _timers = new(StringComparer.Ordinal);
    private readonly HashSet<string> _delivered = new(StringComparer.Ordinal);
    private long _nextToken;
    private bool _disposed;

    public LocalAlertScheduler(Action<string, string> notify)
    {
        _notify = notify ?? throw new ArgumentNullException(nameof(notify));
    }

    public void Sync(IEnumerable<ProviderUsage> usages, bool enabled)
    {
        lock (_lock)
        {
            if (_disposed)
            {
                return;
            }

            if (!enabled)
            {
                CancelAll();
                return;
            }

            DateTimeOffset now = DateTimeOffset.Now;
            IReadOnlyList<AlertEvent> upcoming = AlertEvent.UpcomingEvents(usages, now);
            HashSet<string> desired = upcoming.Select(item => item.Id).ToHashSet(StringComparer.Ordinal);
            foreach (string stale in _timers.Keys.Where(id => !desired.Contains(id)).ToArray())
            {
                ScheduledAlert scheduled = _timers[stale];
                if (scheduled.Event.ResetsAt <= now)
                {
                    // Rebase overdue timers to now after sleep or a forward clock change.
                    Replace(scheduled.Event, TimeSpan.Zero);
                }
                else
                {
                    Cancel(stale);
                }
            }

            foreach (AlertEvent item in upcoming)
            {
                TimeSpan due = item.DueAt - now;
                if (_timers.ContainsKey(item.Id))
                {
                    // Keep an immediate exhaustion timer stable across polls.
                    // Reset timers are rebased to handle backward clock changes.
                    if (item.Kind != AlertKind.Exhausted || due > TimeSpan.Zero)
                    {
                        Replace(item, due > TimeSpan.Zero ? due : TimeSpan.FromSeconds(1));
                    }
                    continue;
                }

                if (_delivered.Contains(item.Id)
                    || item.Kind == AlertKind.Reset && due <= AlertEvent.MinimumLeadTime)
                {
                    // Minimum lead time applies only when arming a new event.
                    continue;
                }

                Schedule(item, due > TimeSpan.Zero ? due : TimeSpan.FromSeconds(1));
            }
        }
    }

    private void Schedule(AlertEvent item, TimeSpan due)
    {
        long token = ++_nextToken;
        System.Threading.Timer timer = new(
            _ => Deliver(item, token),
            null,
            due,
            Timeout.InfiniteTimeSpan);
        _timers[item.Id] = new ScheduledAlert(item, timer, token);
    }

    private void Replace(AlertEvent item, TimeSpan due)
    {
        Cancel(item.Id);
        Schedule(item, due);
    }

    private void Cancel(string id)
    {
        if (_timers.Remove(id, out ScheduledAlert? scheduled))
        {
            scheduled.Timer.Dispose();
        }
    }

    private void Deliver(AlertEvent item, long token)
    {
        lock (_lock)
        {
            if (_disposed
                || !_timers.TryGetValue(item.Id, out ScheduledAlert? scheduled)
                || scheduled.Token != token)
            {
                return;
            }

            TimeSpan remaining = item.DueAt - DateTimeOffset.Now;
            if (remaining > TimeSpan.Zero)
            {
                // A backward clock change can make a previously due relative timer early.
                Replace(item, remaining);
                return;
            }

            _timers.Remove(item.Id);
            scheduled.Timer.Dispose();
            if (!_delivered.Add(item.Id))
            {
                return;
            }
        }

        _notify(item.Title, item.Body);
    }

    private void CancelAll()
    {
        foreach (ScheduledAlert scheduled in _timers.Values)
        {
            scheduled.Timer.Dispose();
        }

        _timers.Clear();
    }

    public void Dispose()
    {
        lock (_lock)
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
            CancelAll();
        }
    }
}
