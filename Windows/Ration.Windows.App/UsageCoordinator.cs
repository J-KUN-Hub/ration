using System.Windows.Threading;
using Ration.Windows.Core;

namespace Ration.Windows.App;

public sealed class UsageCoordinator : IDisposable
{
    public static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(15);

    private readonly CodexUsageSource _codexSource;
    private readonly ClaudeUsageSource _claudeSource;
    private readonly DispatcherTimer _timer;
    private readonly SemaphoreSlim _refreshGate = new(1, 1);
    private SourceFingerprint? _codexFingerprint;
    private SourceFingerprint? _claudeFingerprint;
    private bool _disposed;

    public UsageCoordinator(
        CodexUsageSource? codexSource = null,
        ClaudeUsageSource? claudeSource = null)
    {
        _codexSource = codexSource ?? new CodexUsageSource();
        _claudeSource = claudeSource ?? new ClaudeUsageSource();
        _timer = new DispatcherTimer(DispatcherPriority.Background)
        {
            Interval = PollInterval,
        };
        _timer.Tick += OnTimerTick;
    }

    public ProviderUsage Codex { get; private set; } =
        new(Provider.Codex, error: "불러오는 중", sourceExists: false);

    public ProviderUsage Claude { get; private set; } =
        new(Provider.Claude, error: "불러오는 중", sourceExists: false);

    public bool IsRefreshing { get; private set; }

    public string? LastError { get; private set; }

    public IReadOnlyList<ProviderUsage> Usages => [Codex, Claude];

    public event EventHandler? SnapshotChanged;

    public void Start() => _timer.Start();

    public async Task RefreshAsync(bool force = false)
    {
        if (_disposed)
        {
            return;
        }

        if (force)
        {
            // Resume, clock-change, and manual refreshes must run after an active poll, not disappear.
            await _refreshGate.WaitAsync().ConfigureAwait(true);
        }
        else if (!await _refreshGate.WaitAsync(0).ConfigureAwait(true))
        {
            return;
        }

        if (_disposed)
        {
            _refreshGate.Release();
            return;
        }

        IsRefreshing = true;
        SnapshotChanged?.Invoke(this, EventArgs.Empty);
        DateTimeOffset now = DateTimeOffset.Now;
        if (force)
        {
            _codexFingerprint = null;
            _claudeFingerprint = null;
        }

        try
        {
            Task<SourceReadResult?> codexTask = Task.Run(
                () => _codexSource.Read(now, _codexFingerprint));
            Task<SourceReadResult?> claudeTask = Task.Run(
                () => _claudeSource.Read(now, _claudeFingerprint));
            await Task.WhenAll(codexTask, claudeTask).ConfigureAwait(true);

            SourceReadResult? codexRead = await codexTask.ConfigureAwait(true);
            SourceReadResult? claudeRead = await claudeTask.ConfigureAwait(true);
            if (codexRead is not null)
            {
                Codex = codexRead.Usage;
                _codexFingerprint = codexRead.Fingerprint;
            }

            if (claudeRead is not null)
            {
                if (claudeRead.IsTransientFailure)
                {
                    Claude = (Claude with
                    {
                        Error = claudeRead.Usage.Error,
                        SourceExists = true,
                    }).ReconcileElapsedEstimatedResets(now);
                    // Retry even when a forced read failed against an otherwise unchanged fingerprint.
                    _claudeFingerprint = null;
                }
                else
                {
                    Claude = claudeRead.Usage.ReconcileElapsedEstimatedResets(now);
                    _claudeFingerprint = claudeRead.Fingerprint;
                }
            }
            else
            {
                Claude = Claude.ReconcileElapsedEstimatedResets(now);
            }

            LastError = null;
        }
        catch (Exception exception)
        {
            LastError = $"새로고침 실패: {exception.Message}";
        }
        finally
        {
            IsRefreshing = false;
            _refreshGate.Release();
            SnapshotChanged?.Invoke(this, EventArgs.Empty);
        }
    }

    private async void OnTimerTick(object? sender, EventArgs eventArgs)
    {
        await RefreshAsync().ConfigureAwait(true);
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _timer.Stop();
        _timer.Tick -= OnTimerTick;
    }
}
