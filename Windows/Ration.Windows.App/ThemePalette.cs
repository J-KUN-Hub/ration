using Ration.Windows.Core;

namespace Ration.Windows.App;

public sealed record ThemePalette(
    string Window,
    string Card,
    string Track,
    string Text,
    string Muted,
    string Accent,
    string Plenty,
    string Caution,
    string Low,
    string Border,
    string FontFamily,
    bool IsDark)
{
    public static ThemePalette For(WidgetTheme theme) => theme switch
    {
        WidgetTheme.Reliquary => new(
            "#17130F", "#241D16", "#403326", "#F4E7D0", "#BCA98A", "#D3A85B",
            "#7FC995", "#E0B85D", "#E87863", "#725B3A", "Segoe UI", true),
        WidgetTheme.Halo => new(
            "#F5F8FF", "#FFFFFF", "#DFE8F7", "#16233B", "#66758F", "#6878E8",
            "#38A87A", "#D89A24", "#D65757", "#C9D5EA", "Segoe UI", false),
        WidgetTheme.Terminal => new(
            "#08110C", "#0D1A12", "#183122", "#C8F7D5", "#75A985", "#55E083",
            "#55E083", "#E4C95A", "#FF6E6E", "#28573A", "Cascadia Mono", true),
        WidgetTheme.Tide => new(
            "#091B2B", "#102A40", "#1B405D", "#E4F6FF", "#8DB4C8", "#48BBD9",
            "#55D6B0", "#F0BE5B", "#FF7D73", "#2D5D78", "Segoe UI", true),
        _ => new(
            "#F4F5F7", "#FFFFFF", "#E4E7EC", "#171A21", "#68707D", "#5C6FE8",
            "#2FA36F", "#D49321", "#D64C4C", "#D8DCE3", "Segoe UI", false),
    };
}
