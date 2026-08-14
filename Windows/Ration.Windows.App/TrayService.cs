using System.Drawing;
using System.Windows;
using Ration.Windows.Core;
using WinForms = System.Windows.Forms;

namespace Ration.Windows.App;

public sealed class TrayService : IDisposable
{
    private readonly UsageCoordinator _coordinator;
    private readonly AppSettings _settings;
    private readonly StartupService _startup;
    private readonly MainWindow _window;
    private readonly Action _exit;
    private readonly WinForms.NotifyIcon _notifyIcon;
    private readonly WinForms.ToolStripMenuItem _startupItem;
    private readonly WinForms.ToolStripMenuItem _miniItem;
    private Icon? _currentIcon;
    private bool _disposed;

    public TrayService(
        UsageCoordinator coordinator,
        AppSettings settings,
        StartupService startup,
        MainWindow window,
        Action exit)
    {
        _coordinator = coordinator;
        _settings = settings;
        _startup = startup;
        _window = window;
        _exit = exit;

        WinForms.ContextMenuStrip menu = new();
        WinForms.ToolStripMenuItem openItem = new("Ration 열기");
        openItem.Click += (_, _) => _window.ShowPopup();
        WinForms.ToolStripMenuItem refreshItem = new("새로고침");
        refreshItem.Click += async (_, _) => await _coordinator.RefreshAsync(force: true).ConfigureAwait(true);
        _startupItem = new WinForms.ToolStripMenuItem("Windows 로그인 시 자동 실행");
        _startupItem.Click += OnStartupClick;
        _miniItem = new WinForms.ToolStripMenuItem("우측 상단 미니창 모드");
        _miniItem.Click += (_, _) => _window.ToggleMiniMode();
        WinForms.ToolStripMenuItem exitItem = new("종료");
        exitItem.Click += (_, _) => _exit();
        menu.Items.Add(openItem);
        menu.Items.Add(refreshItem);
        menu.Items.Add(new WinForms.ToolStripSeparator());
        menu.Items.Add(_miniItem);
        menu.Items.Add(_startupItem);
        menu.Items.Add(new WinForms.ToolStripSeparator());
        menu.Items.Add(exitItem);
        menu.Opening += (_, _) =>
        {
            _miniItem.Checked = _settings.MiniMode;
            _startupItem.Checked = _startup.IsEnabled;
        };

        _currentIcon = TrayIconRenderer.Create(null, ThemePalette.For(_settings.Theme).Accent);
        _notifyIcon = new WinForms.NotifyIcon
        {
            Icon = _currentIcon,
            Text = "Ration · 사용량 확인 중",
            Visible = true,
            ContextMenuStrip = menu,
        };
        _notifyIcon.MouseClick += OnMouseClick;
        _coordinator.SnapshotChanged += OnChanged;
        _settings.Changed += OnChanged;
        UpdateIcon();
    }

    public void ShowBalloon(string title, string body)
    {
        if (_disposed)
        {
            return;
        }

        void Show() => _notifyIcon.ShowBalloonTip(
            8_000,
            title,
            body,
            WinForms.ToolTipIcon.Info);

        if (System.Windows.Application.Current.Dispatcher.CheckAccess())
        {
            Show();
        }
        else
        {
            _ = System.Windows.Application.Current.Dispatcher.BeginInvoke(Show);
        }
    }

    private void OnMouseClick(object? sender, WinForms.MouseEventArgs eventArgs)
    {
        if (eventArgs.Button == WinForms.MouseButtons.Left && eventArgs.Clicks == 1)
        {
            _window.TogglePopup();
        }
    }

    private void OnChanged(object? sender, EventArgs eventArgs) => UpdateIcon();

    private void UpdateIcon()
    {
        if (_disposed)
        {
            return;
        }

        TrackedUsage tracked = TraySelection.Select(_coordinator.Usages, _settings);
        ThemePalette palette = ThemePalette.For(_settings.Theme);
        Icon replacement = TrayIconRenderer.Create(tracked.Remaining, palette.Accent);
        Icon? previous = _currentIcon;
        _currentIcon = replacement;
        _notifyIcon.Icon = replacement;
        previous?.Dispose();

        string provider = tracked.Provider?.ShortName() ?? "공급자 없음";
        string value = tracked.AwaitingResetConfirmation
            ? "초기화 확인 대기"
            : tracked.Remaining is double remaining
                ? $"{Formatting.FormatPercent(remaining)} 남음"
                : "사용량 없음";
        string text = $"Ration · {provider} · {value}";
        _notifyIcon.Text = text.Length <= 63 ? text : text[..63];
        _miniItem.Checked = _settings.MiniMode;
        _startupItem.Checked = _startup.IsEnabled;
    }

    private void OnStartupClick(object? sender, EventArgs eventArgs)
    {
        try
        {
            _startup.SetEnabled(!_startup.IsEnabled);
            _startupItem.Checked = _startup.IsEnabled;
        }
        catch (Exception exception)
        {
            ShowBalloon("Ration 자동 실행 설정 실패", exception.Message);
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _coordinator.SnapshotChanged -= OnChanged;
        _settings.Changed -= OnChanged;
        _notifyIcon.MouseClick -= OnMouseClick;
        _notifyIcon.Visible = false;
        _notifyIcon.ContextMenuStrip?.Dispose();
        _notifyIcon.Dispose();
        _currentIcon?.Dispose();
        _currentIcon = null;
    }
}
