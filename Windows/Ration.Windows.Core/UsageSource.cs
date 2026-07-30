namespace Ration.Windows.Core;

public sealed record SourceFingerprint(
    string? Path,
    DateTimeOffset ModifiedAt,
    long Length)
{
    public SourceFingerprint(DateTimeOffset modifiedAt, long length)
        : this(null, modifiedAt, length)
    {
    }

    public DateTimeOffset Modified => ModifiedAt;

    public long Size => Length;
}

public sealed record SourceReadResult(
    ProviderUsage Usage,
    SourceFingerprint? Fingerprint,
    bool IsTransientFailure = false);

public interface IUsageSource
{
    SourceReadResult? Read(DateTimeOffset now, SourceFingerprint? unchangedSince);
}
