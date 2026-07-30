using System.Text.Json;

namespace Ration.Windows.Core;

public sealed record ClaudeSample(
    DateTimeOffset Time,
    IReadOnlyDictionary<string, double> Values);

public sealed class ClaudeUsageSource : IUsageSource
{
    public static IReadOnlyList<(string Key, int Minutes)> Windows { get; } =
        Array.AsReadOnly<(string Key, int Minutes)>([("fh", 300), ("sd", 10_080)]);

    private readonly string? _historyPath;
    private readonly WindowsProviderPathResolver _pathResolver;

    public ClaudeUsageSource(
        string? historyPath = null,
        WindowsProviderPathResolver? pathResolver = null)
    {
        _historyPath = historyPath;
        _pathResolver = pathResolver ?? new WindowsProviderPathResolver();
    }

    public string? HistoryPath => _historyPath ?? _pathResolver.ResolveClaudeHistoryPath();

    public SourceReadResult? Read() => Read(DateTimeOffset.Now, null);

    public SourceReadResult? Read(DateTimeOffset now) => Read(now, null);

    public SourceReadResult? Read(DateTimeOffset now, SourceFingerprint? unchangedSince)
    {
        string? path = HistoryPath;
        if (path is null)
        {
            return MissingResult();
        }

        SourceFingerprint? fingerprint = GetFingerprint(path);
        if (unchangedSince is not null && fingerprint is not null && fingerprint == unchangedSince)
        {
            return null;
        }

        byte[] data;
        try
        {
            data = File.ReadAllBytes(path);
        }
        catch (Exception exception) when (exception is FileNotFoundException or DirectoryNotFoundException)
        {
            return MissingResult();
        }
        catch (Exception exception) when (exception is IOException
                                          or UnauthorizedAccessException
                                          or System.Security.SecurityException)
        {
            return new SourceReadResult(
                new ProviderUsage(
                    Provider.Claude,
                    error: "Claude 사용 기록을 일시적으로 읽을 수 없음",
                    sourceExists: true),
                null,
                IsTransientFailure: true);
        }

        return new SourceReadResult(Parse(data, now), fingerprint);
    }

    public static ProviderUsage Parse(byte[] data, DateTimeOffset now)
    {
        ArgumentNullException.ThrowIfNull(data);

        try
        {
            using JsonDocument document = JsonDocument.Parse(data);
            JsonElement root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object
                || !root.TryGetProperty("samples", out JsonElement rawSamples)
                || rawSamples.ValueKind != JsonValueKind.Array)
            {
                return FormatMismatch();
            }

            List<ClaudeSample> samples = ParseSamples(rawSamples);
            if (samples.Count == 0)
            {
                return new ProviderUsage(Provider.Claude, error: "사용량 샘플 없음");
            }

            ClaudeSample latest = samples[^1];
            List<UsageWindow> windows = [];
            foreach ((string key, int minutes) in Windows)
            {
                if (!latest.Values.TryGetValue(key, out double rawPercent))
                {
                    continue;
                }

                if (Sanity.Percent(rawPercent) is not double percent)
                {
                    return new ProviderUsage(Provider.Claude, error: "Claude가 비정상 사용량 값을 기록함");
                }

                TimeSpan windowLength = TimeSpan.FromMinutes(minutes);
                DateTimeOffset? reset = EstimateResetBoundary(samples, key, windowLength);
                windows.Add(new UsageWindow(
                    WindowKind.Minutes(minutes),
                    percent,
                    reset,
                    ResetIsEstimate: reset.HasValue,
                    AwaitingResetConfirmation: reset is DateTimeOffset boundary && boundary <= now));
            }

            return new ProviderUsage(
                Provider.Claude,
                windows,
                sampledAt: latest.Time,
                error: windows.Count == 0 ? "한도 정보 없음 (구독 계정만 제공)" : null);
        }
        catch (JsonException)
        {
            return FormatMismatch();
        }
    }

    public static ProviderUsage Parse(string json, DateTimeOffset now)
    {
        ArgumentNullException.ThrowIfNull(json);
        return Parse(System.Text.Encoding.UTF8.GetBytes(json), now);
    }

    public static DateTimeOffset? EstimateReset(
        IReadOnlyList<ClaudeSample> samples,
        string key,
        TimeSpan windowLength,
        DateTimeOffset now)
    {
        DateTimeOffset? estimate = EstimateResetBoundary(samples, key, windowLength);
        return estimate is DateTimeOffset value && value - now > -windowLength ? value : null;
    }

    public static DateTimeOffset? EstimateReset(
        IReadOnlyList<ClaudeSample> samples,
        string key,
        TimeSpan windowLength) =>
        EstimateReset(samples, key, windowLength, DateTimeOffset.Now);

    public static DateTimeOffset? EstimateReset(
        IReadOnlyList<ClaudeSample> samples,
        string key,
        double windowLengthSeconds,
        DateTimeOffset now) =>
        EstimateReset(samples, key, TimeSpan.FromSeconds(windowLengthSeconds), now);

    /// <summary>The parser keeps an elapsed boundary so repeated 100% samples cannot falsely confirm rollover.</summary>
    private static DateTimeOffset? EstimateResetBoundary(
        IReadOnlyList<ClaudeSample> samples,
        string key,
        TimeSpan windowLength)
    {
        ClaudeSample[] series = samples.Where(sample => sample.Values.ContainsKey(key)).ToArray();
        if (series.Length < 2)
        {
            return null;
        }

        int resetIndex = -1;
        for (int index = series.Length - 1; index > 0; index--)
        {
            if (series[index].Values[key] < series[index - 1].Values[key] - 2d)
            {
                resetIndex = index;
                break;
            }
        }

        if (resetIndex < 0)
        {
            return null;
        }

        int openIndex = resetIndex;
        while (openIndex < series.Length && series[openIndex].Values[key] == 0d)
        {
            openIndex++;
        }

        if (openIndex >= series.Length || openIndex == 0)
        {
            return null;
        }

        DateTimeOffset earliest = series[openIndex - 1].Time;
        DateTimeOffset latest = series[openIndex].Time;
        TimeSpan tolerance = TimeSpan.FromSeconds(Math.Max(20d * 60d, windowLength.TotalSeconds / 60d));
        if (latest - earliest > tolerance)
        {
            return null;
        }

        return latest + windowLength;
    }

    private static List<ClaudeSample> ParseSamples(JsonElement rawSamples)
    {
        List<ClaudeSample> samples = [];
        foreach (JsonElement entry in rawSamples.EnumerateArray())
        {
            if (entry.ValueKind != JsonValueKind.Object
                || !entry.TryGetProperty("t", out JsonElement timeElement)
                || timeElement.ValueKind != JsonValueKind.Number
                || !timeElement.TryGetDouble(out double milliseconds)
                || !double.IsFinite(milliseconds)
                || milliseconds <= 0d
                || !entry.TryGetProperty("u", out JsonElement bucket)
                || bucket.ValueKind != JsonValueKind.Object)
            {
                continue;
            }

            DateTimeOffset time;
            try
            {
                time = DateTimeOffset.UnixEpoch.AddMilliseconds(milliseconds);
            }
            catch (ArgumentOutOfRangeException)
            {
                continue;
            }

            Dictionary<string, double> values = new(StringComparer.Ordinal);
            foreach (JsonProperty property in bucket.EnumerateObject())
            {
                if (property.Value.ValueKind == JsonValueKind.Number
                    && property.Value.TryGetDouble(out double value)
                    && double.IsFinite(value))
                {
                    values[property.Name] = value;
                }
            }

            if (values.Count > 0)
            {
                samples.Add(new ClaudeSample(time, values));
            }
        }

        samples.Sort(static (left, right) => left.Time.CompareTo(right.Time));
        return samples;
    }

    private static SourceFingerprint? GetFingerprint(string path)
    {
        try
        {
            FileInfo info = new(path);
            if (!info.Exists)
            {
                return null;
            }

            return new SourceFingerprint(
                path,
                new DateTimeOffset(info.LastWriteTimeUtc),
                info.Length);
        }
        catch (Exception exception) when (exception is IOException
                                          or UnauthorizedAccessException
                                          or System.Security.SecurityException)
        {
            return null;
        }
    }

    private static SourceReadResult MissingResult() => new(
        new ProviderUsage(
            Provider.Claude,
            error: "Claude 사용 기록 없음",
            sourceExists: false),
        null);

    private static ProviderUsage FormatMismatch() =>
        new(Provider.Claude, error: "Claude 사용량 파일 형식 불일치");
}
