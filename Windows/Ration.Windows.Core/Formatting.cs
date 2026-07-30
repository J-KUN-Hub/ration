using System.Globalization;

namespace Ration.Windows.Core;

public static class Formatting
{
    private static readonly CultureInfo KoreanCulture = CultureInfo.GetCultureInfo("ko-KR");

    public static string FormatPercent(double value) =>
        value.ToString("F0", CultureInfo.InvariantCulture) + "%";

    public static string? FormatReset(DateTimeOffset? date, bool estimate = false) =>
        FormatReset(date, estimate, DateTimeOffset.Now);

    public static string? FormatReset(DateTimeOffset? date, bool estimate, DateTimeOffset now)
    {
        if (date is not DateTimeOffset reset)
        {
            return null;
        }

        DateTimeOffset localReset = reset.ToLocalTime();
        DateTimeOffset localNow = now.ToLocalTime();
        string prefix = estimate ? "약 " : string.Empty;
        string clock = localReset.Date == localNow.Date
            ? localReset.ToString("HH:mm", KoreanCulture)
            : localReset.ToString("M'/'d HH:mm", KoreanCulture);

        double totalSeconds = (reset - now).TotalSeconds;
        if (totalSeconds <= 0d)
        {
            return $"{prefix}{clock} 창 만료 · 다음 사용 시 초기화";
        }

        long seconds = (long)totalSeconds;
        long hours = seconds / 3_600;
        long minutes = seconds % 3_600 / 60;
        string away = hours switch
        {
            >= 24 => $"{hours / 24}일 {hours % 24}시간 후",
            > 0 => $"{hours}시간 {minutes}분 후",
            _ => $"{minutes}분 후",
        };
        return $"{prefix}{clock} 초기화 ({away})";
    }

    public static string FormatAge(DateTimeOffset? date) =>
        FormatAge(date, DateTimeOffset.Now);

    public static string FormatAge(DateTimeOffset? date, DateTimeOffset now)
    {
        if (date is not DateTimeOffset sampledAt)
        {
            return "알 수 없음";
        }

        long seconds = (long)(now - sampledAt).TotalSeconds;
        if (seconds < 90)
        {
            return "방금";
        }

        if (seconds < 3_600)
        {
            return $"{seconds / 60}분 전";
        }

        if (seconds < 86_400)
        {
            return $"{seconds / 3_600}시간 전";
        }

        return $"{seconds / 86_400}일 전";
    }

    public static string FmtPercent(double value) => FormatPercent(value);

    public static string? FmtReset(DateTimeOffset? date, bool estimate = false) =>
        FormatReset(date, estimate);

    public static string? FmtReset(DateTimeOffset? date, bool estimate, DateTimeOffset now) =>
        FormatReset(date, estimate, now);

    public static string FmtAge(DateTimeOffset? date) => FormatAge(date);

    public static string FmtAge(DateTimeOffset? date, DateTimeOffset now) => FormatAge(date, now);
}
