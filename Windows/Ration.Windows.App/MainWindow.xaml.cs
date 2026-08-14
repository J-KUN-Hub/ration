using System.ComponentModel;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shell;
using Ration.Windows.Core;
using Brush = System.Windows.Media.Brush;
using Color = System.Windows.Media.Color;
using ColorConverter = System.Windows.Media.ColorConverter;
using FontFamily = System.Windows.Media.FontFamily;
using HorizontalAlignment = System.Windows.HorizontalAlignment;
using Orientation = System.Windows.Controls.Orientation;

namespace Ration.Windows.App;

public partial class MainWindow : Window
{
    private const double MinimumWindowWidth = 300;
    private const double MinimumWindowHeight = 360;
    private const double MaximumWindowWidth = 760;
    private const double MaximumWindowHeight = 780;
    private const double MiniWindowWidth = 244;
    private const double MiniWindowHeight = 84;
    private readonly UsageCoordinator _coordinator;
    private readonly AppSettings _settings;
    private readonly StartupService _startup;
    private bool _loadingControls;
    private bool _allowClose;
    private System.Windows.Size _expandedSize;

    public MainWindow(
        UsageCoordinator coordinator,
        AppSettings settings,
        StartupService startup)
    {
        _coordinator = coordinator;
        _settings = settings;
        _startup = startup;
        InitializeComponent();
        Width = ClampDimension(_settings.WindowWidth, MinimumWindowWidth, MaximumWindowWidth, 392);
        Height = ClampDimension(_settings.WindowHeight, MinimumWindowHeight, MaximumWindowHeight, 560);
        _expandedSize = new System.Windows.Size(Width, Height);
        ApplyWindowMode(_settings.MiniMode);
        Loaded += OnLoaded;
        _coordinator.SnapshotChanged += OnSnapshotChanged;
        _settings.Changed += OnSettingsChanged;
    }

    public event EventHandler? ExitRequested;

    public void TogglePopup()
    {
        if (_settings.MiniMode)
        {
            SetMiniMode(false);
            return;
        }

        if (IsVisible)
        {
            Hide();
        }
        else
        {
            ShowPopup();
        }
    }

    public void ShowPopup()
    {
        if (_settings.MiniMode)
        {
            ShowMiniWidget();
            return;
        }

        RefreshView();
        if (!IsVisible)
        {
            Show();
        }

        PositionAtBottomRight();
        Activate();
    }

    public void ShowMiniWidget()
    {
        ApplyWindowMode(true);
        RefreshView();
        if (!IsVisible)
        {
            Show();
        }

        PositionAtTopRight();
    }

    public void ToggleMiniMode() => SetMiniMode(!_settings.MiniMode);

    public void RefreshView()
    {
        if (!Dispatcher.CheckAccess())
        {
            _ = Dispatcher.BeginInvoke(RefreshView);
            return;
        }

        ApplyTheme();
        SyncControls();
        RebuildProviders();
        UpdateApplicationPresence();

        StatusText.Text = _coordinator.IsRefreshing
            ? "새로고침 중…"
            : _coordinator.LastError
                ?? _settings.LastSaveError
                ?? "15초마다 자동 갱신";
        RefreshButton.IsEnabled = !_coordinator.IsRefreshing;
    }

    public void AllowCloseAndClose()
    {
        _allowClose = true;
        Close();
    }

    private void OnLoaded(object sender, RoutedEventArgs eventArgs) => RefreshView();

    private void OnSnapshotChanged(object? sender, EventArgs eventArgs) => RefreshView();

    private void OnSettingsChanged(object? sender, EventArgs eventArgs) => RefreshView();

    private void ApplyTheme()
    {
        ThemePalette palette = ThemePalette.For(_settings.Theme);
        Resources["WindowBrush"] = ToBrush(palette.Window);
        Resources["CardBrush"] = ToBrush(palette.Card);
        Resources["TrackBrush"] = ToBrush(palette.Track);
        Resources["TextBrush"] = ToBrush(palette.Text);
        Resources["MutedBrush"] = ToBrush(palette.Muted);
        Resources["AccentBrush"] = ToBrush(palette.Accent);
        Resources["BorderBrush"] = ToBrush(palette.Border);
        FontFamily = new FontFamily(palette.FontFamily);
    }

    private void SyncControls()
    {
        _loadingControls = true;
        try
        {
            ThemeCombo.ItemsSource = Enum.GetValues<WidgetTheme>()
                .Select(value => new ChoiceItem<WidgetTheme>(value, value.Label()))
                .ToArray();
            Select(ThemeCombo, _settings.Theme);

            ProviderVisibility[] visibilities = Enum.GetValues<ProviderVisibility>();
            CodexVisibilityCombo.ItemsSource = visibilities
                .Select(value => new ChoiceItem<ProviderVisibility>(value, value.Label()))
                .ToArray();
            ClaudeVisibilityCombo.ItemsSource = visibilities
                .Select(value => new ChoiceItem<ProviderVisibility>(value, value.Label()))
                .ToArray();
            Select(CodexVisibilityCombo, _settings.CodexVisibility);
            Select(ClaudeVisibilityCombo, _settings.ClaudeVisibility);

            IReadOnlyList<ProviderUsage> visible = TraySelection.VisibleUsages(_coordinator.Usages, _settings);
            List<ChoiceItem<IconSource>> iconChoices =
            [
                new ChoiceItem<IconSource>(IconSource.Auto, IconSource.Auto.Label()),
            ];
            foreach (ProviderUsage usage in visible)
            {
                IconSource source = usage.Provider == Provider.Codex ? IconSource.Codex : IconSource.Claude;
                iconChoices.Add(new ChoiceItem<IconSource>(source, source.Label()));
            }

            IconSourceCombo.ItemsSource = iconChoices;
            Select(IconSourceCombo, _settings.IconSource);
            if (IconSourceCombo.SelectedItem is null)
            {
                IconSourceCombo.SelectedIndex = 0;
            }

            LocalAlertsCheck.IsChecked = _settings.LocalAlertsEnabled;
            MiniModeCheck.IsChecked = _settings.MiniMode;
            StartupCheck.IsChecked = _startup.IsEnabled;
        }
        finally
        {
            _loadingControls = false;
        }
    }

    private void RebuildProviders()
    {
        ProviderHost.Children.Clear();
        IReadOnlyList<ProviderUsage> visible = TraySelection.VisibleUsages(_coordinator.Usages, _settings);
        NoProvidersText.Visibility = visible.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        foreach (ProviderUsage usage in visible)
        {
            ProviderHost.Children.Add(CreateProviderCard(usage));
        }

        Provider[] hidden = _coordinator.Usages
            .Where(usage => visible.All(item => item.Provider != usage.Provider))
            .Select(usage => usage.Provider)
            .ToArray();
        HiddenNotice.Visibility = hidden.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        HiddenNotice.Text = hidden.Length == 0
            ? string.Empty
            : $"숨김: {string.Join(", ", hidden.Select(provider => provider.Title()))}";
    }

    private void UpdateApplicationPresence()
    {
        TrackedUsage tracked = TraySelection.Select(_coordinator.Usages, _settings);
        string provider = tracked.Provider?.ShortName() ?? "사용량";
        string value = tracked.AwaitingResetConfirmation
            ? "초기화 확인 대기"
            : tracked.Remaining is double remaining
                ? Formatting.FormatPercent(remaining)
                : "—";
        string description = $"Ration · {provider} {value}";
        Title = description;

        TaskbarItemInfo ??= new TaskbarItemInfo();
        TaskbarItemInfo.Description = description;
        if (tracked.Remaining is double percentage && !tracked.AwaitingResetConfirmation)
        {
            TaskbarItemInfo.ProgressState = TaskbarItemProgressState.Normal;
            TaskbarItemInfo.ProgressValue = Math.Clamp(percentage / 100d, 0d, 1d);
        }
        else
        {
            TaskbarItemInfo.ProgressState = TaskbarItemProgressState.None;
        }

        MiniProviderText.Text = provider;
        MiniValueText.Text = value;
        MiniProgress.Value = tracked.Remaining ?? 0;
    }

    private Border CreateProviderCard(ProviderUsage usage)
    {
        ThemePalette palette = ThemePalette.For(_settings.Theme);
        Border card = new()
        {
            Background = ToBrush(palette.Card),
            BorderBrush = ToBrush(palette.Border),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(12),
            Margin = new Thickness(0, 0, 0, 9),
        };
        AutomationProperties.SetName(card, usage.Provider.Title());

        StackPanel content = new();
        card.Child = content;
        Grid header = new();
        header.ColumnDefinitions.Add(new ColumnDefinition());
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        TextBlock title = new()
        {
            Text = usage.Provider.Title(),
            FontWeight = FontWeights.Bold,
            FontSize = 14,
        };
        header.Children.Add(title);

        List<string> notes = [];
        if (!string.IsNullOrWhiteSpace(usage.DetectedPlan))
        {
            notes.Add(usage.DetectedPlan!);
        }

        if (!string.IsNullOrWhiteSpace(usage.CreditBalance))
        {
            notes.Add($"크레딧 {usage.CreditBalance}");
        }

        notes.Add(Formatting.FormatAge(usage.SampledAt));
        if (usage.IsStale(DateTimeOffset.Now))
        {
            notes.Add("오래됨");
        }

        TextBlock note = new()
        {
            Text = string.Join(" · ", notes),
            Foreground = ToBrush(palette.Muted),
            FontSize = 10.5,
            VerticalAlignment = VerticalAlignment.Center,
        };
        Grid.SetColumn(note, 1);
        header.Children.Add(note);
        content.Children.Add(header);

        if (usage.Windows.Count == 0)
        {
            content.Children.Add(new TextBlock
            {
                Text = usage.Error ?? "사용량 정보 없음",
                Foreground = ToBrush(palette.Muted),
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 8, 0, 0),
            });
            return card;
        }

        foreach (UsageWindow window in usage.Windows)
        {
            content.Children.Add(CreateWindowRow(window, palette));
        }

        if (!string.IsNullOrWhiteSpace(usage.Error))
        {
            content.Children.Add(new TextBlock
            {
                Text = usage.Error,
                Foreground = ToBrush(palette.Muted),
                FontSize = 10.5,
                Margin = new Thickness(0, 6, 0, 0),
            });
        }

        return card;
    }

    private static FrameworkElement CreateWindowRow(UsageWindow window, ThemePalette palette)
    {
        StackPanel row = new() { Margin = new Thickness(0, 10, 0, 0) };
        Grid headline = new();
        headline.ColumnDefinitions.Add(new ColumnDefinition());
        headline.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        headline.Children.Add(new TextBlock
        {
            Text = window.Label,
            FontWeight = FontWeights.SemiBold,
        });

        double? remaining = window.DisplayRemainingPercent;
        string state;
        string amount;
        Brush stateBrush;
        if (remaining is double value)
        {
            Pressure pressure = value.ToPressure();
            state = pressure.Word();
            amount = $"{Formatting.FormatPercent(value)} 남음";
            stateBrush = ToBrush(pressure switch
            {
                Pressure.Plenty => palette.Plenty,
                Pressure.Caution => palette.Caution,
                _ => palette.Low,
            });
        }
        else
        {
            state = "확인 대기";
            amount = "—";
            stateBrush = ToBrush(palette.Muted);
        }

        StackPanel valueStack = new() { Orientation = Orientation.Horizontal };
        valueStack.Children.Add(new TextBlock
        {
            Text = state,
            Foreground = stateBrush,
            FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(0, 0, 7, 0),
        });
        valueStack.Children.Add(new TextBlock
        {
            Text = amount,
            FontFamily = new FontFamily("Cascadia Mono, Consolas"),
            FontWeight = FontWeights.SemiBold,
        });
        Grid.SetColumn(valueStack, 1);
        headline.Children.Add(valueStack);
        row.Children.Add(headline);

        Border gaugeShell = new()
        {
            Height = 10,
            Background = ToBrush(palette.Track),
            CornerRadius = new CornerRadius(5),
            Margin = new Thickness(0, 6, 0, 5),
            ClipToBounds = true,
        };
        Grid gauge = new();
        gaugeShell.Child = gauge;
        if (remaining is double gaugeValue)
        {
            Border fill = new()
            {
                Background = stateBrush,
                HorizontalAlignment = HorizontalAlignment.Right,
                CornerRadius = new CornerRadius(5),
                MinWidth = gaugeValue > 0 ? 2 : 0,
            };
            gauge.Children.Add(fill);
            gauge.SizeChanged += (_, _) => fill.Width = gauge.ActualWidth * Math.Clamp(gaugeValue / 100d, 0d, 1d);
        }
        else
        {
            gauge.Children.Add(new TextBlock
            {
                Text = "—",
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = ToBrush(palette.Muted),
                FontSize = 9,
                FontWeight = FontWeights.Bold,
            });
        }

        row.Children.Add(gaugeShell);
        string caption = window.AwaitingResetConfirmation
            ? $"마지막 확인 사용 {Formatting.FormatPercent(window.UsedPercent)} · 예상 초기화 시각 경과 · 사용률 하락 확인 대기"
            : $"사용 {Formatting.FormatPercent(window.UsedPercent)}";
        string? reset = window.AwaitingResetConfirmation
            ? null
            : Formatting.FormatReset(window.ResetsAt, window.ResetIsEstimate);
        if (!string.IsNullOrWhiteSpace(reset))
        {
            caption += $" · {reset}";
        }

        row.Children.Add(new TextBlock
        {
            Text = caption,
            Foreground = ToBrush(palette.Muted),
            FontSize = 10.5,
            TextWrapping = TextWrapping.Wrap,
        });
        AutomationProperties.SetName(row, $"{window.Label}, {state}, {amount}, {caption}");
        return row;
    }

    private static SolidColorBrush ToBrush(string hex) =>
        new((Color)ColorConverter.ConvertFromString(hex)!);

    private static void Select<T>(System.Windows.Controls.ComboBox comboBox, T value)
        where T : struct, Enum
    {
        comboBox.SelectedItem = comboBox.Items
            .OfType<ChoiceItem<T>>()
            .FirstOrDefault(item => EqualityComparer<T>.Default.Equals(item.Value, value));
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs eventArgs) =>
        await _coordinator.RefreshAsync(force: true).ConfigureAwait(true);

    private void OnThemeChanged(object sender, SelectionChangedEventArgs eventArgs)
    {
        if (_loadingControls || ThemeCombo.SelectedItem is not ChoiceItem<WidgetTheme> choice)
        {
            return;
        }

        _settings.Theme = choice.Value;
        _settings.Commit();
    }

    private void OnIconSourceChanged(object sender, SelectionChangedEventArgs eventArgs)
    {
        if (_loadingControls || IconSourceCombo.SelectedItem is not ChoiceItem<IconSource> choice)
        {
            return;
        }

        _settings.IconSource = choice.Value;
        _settings.Commit();
    }

    private void OnCodexVisibilityChanged(object sender, SelectionChangedEventArgs eventArgs)
    {
        if (_loadingControls || CodexVisibilityCombo.SelectedItem is not ChoiceItem<ProviderVisibility> choice)
        {
            return;
        }

        _settings.CodexVisibility = choice.Value;
        _settings.Commit();
    }

    private void OnClaudeVisibilityChanged(object sender, SelectionChangedEventArgs eventArgs)
    {
        if (_loadingControls || ClaudeVisibilityCombo.SelectedItem is not ChoiceItem<ProviderVisibility> choice)
        {
            return;
        }

        _settings.ClaudeVisibility = choice.Value;
        _settings.Commit();
    }

    private void OnLocalAlertsChanged(object sender, RoutedEventArgs eventArgs)
    {
        if (_loadingControls)
        {
            return;
        }

        _settings.LocalAlertsEnabled = LocalAlertsCheck.IsChecked == true;
        _settings.Commit();
    }

    private void OnMiniModeChanged(object sender, RoutedEventArgs eventArgs)
    {
        if (!_loadingControls)
        {
            SetMiniMode(MiniModeCheck.IsChecked == true);
        }
    }

    private void OnStartupChanged(object sender, RoutedEventArgs eventArgs)
    {
        if (_loadingControls)
        {
            return;
        }

        try
        {
            _startup.SetEnabled(StartupCheck.IsChecked == true);
            StatusText.Text = _startup.IsEnabled ? "자동 실행 켜짐" : "자동 실행 꺼짐";
        }
        catch (Exception exception)
        {
            StatusText.Text = $"자동 실행 설정 실패: {exception.Message}";
            _loadingControls = true;
            StartupCheck.IsChecked = _startup.IsEnabled;
            _loadingControls = false;
        }
    }

    private void OnHideClick(object sender, RoutedEventArgs eventArgs) => Hide();

    private void OnExpandMiniClick(object sender, RoutedEventArgs eventArgs) => SetMiniMode(false);

    private void OnExitClick(object sender, RoutedEventArgs eventArgs) =>
        ExitRequested?.Invoke(this, EventArgs.Empty);

    private void OnHeaderMouseDown(object sender, MouseButtonEventArgs eventArgs)
    {
        if (eventArgs.LeftButton != MouseButtonState.Pressed)
        {
            return;
        }

        try
        {
            DragMove();
        }
        catch (InvalidOperationException)
        {
            // A click released before DragMove starts is harmless.
        }
    }

    private void OnKeyDown(object sender, System.Windows.Input.KeyEventArgs eventArgs)
    {
        if (eventArgs.Key == Key.Escape)
        {
            Hide();
        }
    }

    private void OnSizeChanged(object sender, SizeChangedEventArgs eventArgs)
    {
        if (IsLoaded && !_settings.MiniMode)
        {
            _expandedSize = eventArgs.NewSize;
            _settings.WindowWidth = _expandedSize.Width;
            _settings.WindowHeight = _expandedSize.Height;
        }
    }

    private void SetMiniMode(bool enabled)
    {
        if (_settings.MiniMode == enabled)
        {
            return;
        }

        if (enabled)
        {
            _expandedSize = new System.Windows.Size(ActualWidth, ActualHeight);
            _settings.WindowWidth = _expandedSize.Width;
            _settings.WindowHeight = _expandedSize.Height;
        }

        _settings.MiniMode = enabled;
        _settings.Commit();
        ApplyWindowMode(enabled);
        if (enabled)
        {
            ShowMiniWidget();
        }
        else
        {
            ShowPopup();
        }
    }

    private void ApplyWindowMode(bool mini)
    {
        FullHost.Visibility = mini ? Visibility.Collapsed : Visibility.Visible;
        MiniHost.Visibility = mini ? Visibility.Visible : Visibility.Collapsed;
        if (mini)
        {
            MinWidth = MaxWidth = MiniWindowWidth;
            MinHeight = MaxHeight = MiniWindowHeight;
            Width = MiniWindowWidth;
            Height = MiniWindowHeight;
            ResizeMode = ResizeMode.NoResize;
            return;
        }

        MinWidth = MinimumWindowWidth;
        MinHeight = MinimumWindowHeight;
        MaxWidth = MaximumWindowWidth;
        MaxHeight = MaximumWindowHeight;
        ResizeMode = ResizeMode.CanResize;
        Width = _expandedSize.Width;
        Height = _expandedSize.Height;
    }

    private void PositionAtBottomRight()
    {
        UpdateLayout();
        Rect workArea = SystemParameters.WorkArea;
        Left = Math.Max(workArea.Left + 8, workArea.Right - ActualWidth - 12);
        Top = Math.Max(workArea.Top + 8, workArea.Bottom - ActualHeight - 12);
    }

    private void PositionAtTopRight()
    {
        UpdateLayout();
        Rect workArea = SystemParameters.WorkArea;
        Left = Math.Max(workArea.Left + 8, workArea.Right - ActualWidth - 12);
        Top = workArea.Top + 12;
    }

    private static double ClampDimension(double value, double minimum, double maximum, double fallback) =>
        double.IsFinite(value) && value >= minimum && value <= maximum ? value : fallback;

    private void OnClosing(object? sender, CancelEventArgs eventArgs)
    {
        if (_allowClose)
        {
            _coordinator.SnapshotChanged -= OnSnapshotChanged;
            _settings.Changed -= OnSettingsChanged;
            return;
        }

        eventArgs.Cancel = true;
        Hide();
    }

    private sealed record ChoiceItem<T>(T Value, string Label)
    {
        public override string ToString() => Label;
    }
}
