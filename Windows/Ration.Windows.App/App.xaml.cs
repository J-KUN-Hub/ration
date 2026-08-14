using System.Threading;
using System.Windows;
using Microsoft.Win32;
using Ration.Windows.Core;

namespace Ration.Windows.App;

public partial class App : System.Windows.Application
{
    private Mutex? _singleInstance;
    private AppSettings? _settings;
    private StartupService? _startup;
    private UsageCoordinator? _coordinator;
    private MainWindow? _window;
    private TrayService? _tray;
    private LocalAlertScheduler? _alerts;
    private bool _exiting;

    protected override async void OnStartup(StartupEventArgs eventArgs)
    {
        base.OnStartup(eventArgs);
        _singleInstance = new Mutex(initiallyOwned: true, @"Local\Ration.Windows", out bool createdNew);
        if (!createdNew)
        {
            _exiting = true;
            Shutdown();
            return;
        }

        _settings = AppSettings.Load();
        _startup = new StartupService();
        _coordinator = new UsageCoordinator();
        _window = new MainWindow(_coordinator, _settings, _startup);
        _window.ExitRequested += OnExitRequested;
        _tray = new TrayService(_coordinator, _settings, _startup, _window, ExitApplication);
        _alerts = new LocalAlertScheduler(_tray.ShowBalloon);

        _coordinator.SnapshotChanged += OnStateChanged;
        _settings.Changed += OnStateChanged;
        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        SystemEvents.TimeChanged += OnTimeChanged;

        await _coordinator.RefreshAsync(force: true).ConfigureAwait(true);
        _coordinator.Start();
        if (_settings.MiniMode)
        {
            _window.ShowMiniWidget();
        }
        else if (eventArgs.Args.Contains("--show", StringComparer.OrdinalIgnoreCase))
        {
            _window.ShowPopup();
        }
    }

    private void OnStateChanged(object? sender, EventArgs eventArgs)
    {
        if (_coordinator is null || _settings is null || _alerts is null)
        {
            return;
        }

        IReadOnlyList<ProviderUsage> visible = TraySelection.VisibleUsages(
            _coordinator.Usages,
            _settings);
        _alerts.Sync(visible, _settings.LocalAlertsEnabled);
    }

    private void OnPowerModeChanged(object sender, PowerModeChangedEventArgs eventArgs)
    {
        if (eventArgs.Mode == PowerModes.Resume)
        {
            ForceRefreshOnDispatcher();
        }
    }

    private void OnTimeChanged(object? sender, EventArgs eventArgs) => ForceRefreshOnDispatcher();

    private void ForceRefreshOnDispatcher()
    {
        if (_coordinator is null || _exiting)
        {
            return;
        }

        _ = Dispatcher.BeginInvoke(new Action(async () =>
        {
            if (_coordinator is not null)
            {
                await _coordinator.RefreshAsync(force: true).ConfigureAwait(true);
            }
        }));
    }

    private void OnExitRequested(object? sender, EventArgs eventArgs) => ExitApplication();

    private void ExitApplication()
    {
        if (_exiting)
        {
            return;
        }

        _exiting = true;
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        SystemEvents.TimeChanged -= OnTimeChanged;
        if (_coordinator is not null)
        {
            _coordinator.SnapshotChanged -= OnStateChanged;
        }

        if (_settings is not null)
        {
            _settings.Changed -= OnStateChanged;
            _settings.Save();
        }

        if (_window is not null)
        {
            _window.ExitRequested -= OnExitRequested;
        }

        _alerts?.Dispose();
        _coordinator?.Dispose();
        _tray?.Dispose();
        _window?.AllowCloseAndClose();
        Shutdown();
    }

    protected override void OnExit(ExitEventArgs eventArgs)
    {
        if (!_exiting)
        {
            ExitApplication();
        }

        try
        {
            _singleInstance?.ReleaseMutex();
        }
        catch (ApplicationException)
        {
            // This process did not own the mutex (second-instance path).
        }

        _singleInstance?.Dispose();
        base.OnExit(eventArgs);
    }
}
