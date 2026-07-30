using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace Ration.Windows.App;

public static class TrayIconRenderer
{
    public static Icon Create(double? remaining, string accentHex)
    {
        using Bitmap bitmap = new(32, 32, PixelFormat.Format32bppArgb);
        using Graphics graphics = Graphics.FromImage(bitmap);
        graphics.Clear(Color.Transparent);
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        Color outline = SystemColors.ControlText;
        Color accent = ColorTranslator.FromHtml(accentHex);
        using Pen shellPen = new(outline, 2.2f);
        using Pen dashPen = new(outline, 2.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round };
        using SolidBrush tipBrush = new(outline);
        using SolidBrush fillBrush = new(accent);

        RectangleF shell = new(3.5f, 7.5f, 24f, 17f);
        graphics.DrawRoundedRectangle(shellPen, shell, 3.2f);
        graphics.FillRectangle(tipBrush, 28f, 12f, 2.8f, 8f);

        if (remaining is double value)
        {
            float fraction = (float)Math.Clamp(value / 100d, 0d, 1d);
            float width = fraction <= 0f ? 0f : Math.Max(2f, 19f * fraction);
            if (width > 0f)
            {
                RectangleF fill = new(25f - width, 10.5f, width, 11f);
                graphics.FillRoundedRectangle(fillBrush, fill, 1.7f);
            }
        }
        else
        {
            graphics.DrawLine(dashPen, 11f, 16f, 20f, 16f);
        }

        IntPtr handle = bitmap.GetHicon();
        try
        {
            using Icon borrowed = Icon.FromHandle(handle);
            return (Icon)borrowed.Clone();
        }
        finally
        {
            _ = DestroyIcon(handle);
        }
    }

    private static void DrawRoundedRectangle(this Graphics graphics, Pen pen, RectangleF rectangle, float radius)
    {
        using GraphicsPath path = RoundedPath(rectangle, radius);
        graphics.DrawPath(pen, path);
    }

    private static void FillRoundedRectangle(this Graphics graphics, Brush brush, RectangleF rectangle, float radius)
    {
        using GraphicsPath path = RoundedPath(rectangle, radius);
        graphics.FillPath(brush, path);
    }

    private static GraphicsPath RoundedPath(RectangleF rectangle, float radius)
    {
        float diameter = radius * 2f;
        GraphicsPath path = new();
        path.AddArc(rectangle.Left, rectangle.Top, diameter, diameter, 180f, 90f);
        path.AddArc(rectangle.Right - diameter, rectangle.Top, diameter, diameter, 270f, 90f);
        path.AddArc(rectangle.Right - diameter, rectangle.Bottom - diameter, diameter, diameter, 0f, 90f);
        path.AddArc(rectangle.Left, rectangle.Bottom - diameter, diameter, diameter, 90f, 90f);
        path.CloseFigure();
        return path;
    }

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DestroyIcon(IntPtr handle);
}
