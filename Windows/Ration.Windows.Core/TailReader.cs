using System.Text;

namespace Ration.Windows.Core;

public static class TailReader
{
    public const int DefaultChunkSize = 256 * 1_024;
    public const int DefaultScanLimit = 8 * 1_024 * 1_024;

    private static readonly UTF8Encoding StrictUtf8 = new(false, true);

    public static string? LastLineContaining(
        string needle,
        string path,
        int scanLimit = DefaultScanLimit,
        int chunkSize = DefaultChunkSize,
        Func<string, bool>? acceptLine = null)
    {
        ArgumentNullException.ThrowIfNull(needle);
        ArgumentNullException.ThrowIfNull(path);
        if (needle.Length == 0 || scanLimit <= 0 || chunkSize <= 0)
        {
            return null;
        }

        acceptLine ??= static _ => true;
        byte[] needleBytes = Encoding.UTF8.GetBytes(needle);
        try
        {
            using FileStream stream = new(
                path,
                FileMode.Open,
                FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete,
                bufferSize: 4_096,
                FileOptions.RandomAccess);
            long fileSize = stream.Length;
            if (fileSize == 0)
            {
                return null;
            }

            long floor = Math.Max(0L, fileSize - scanLimit);
            long offset = fileSize;
            byte[] carry = [];

            while (offset > floor)
            {
                int readSize = (int)Math.Min(chunkSize, offset - floor);
                long start = offset - readSize;
                stream.Position = start;

                byte[] chunk = new byte[readSize];
                int totalRead = 0;
                while (totalRead < readSize)
                {
                    int count = stream.Read(chunk, totalRead, readSize - totalRead);
                    if (count == 0)
                    {
                        break;
                    }

                    totalRead += count;
                }

                if (totalRead == 0)
                {
                    return null;
                }

                offset = start;
                byte[] buffer = new byte[totalRead + carry.Length];
                Buffer.BlockCopy(chunk, 0, buffer, 0, totalRead);
                Buffer.BlockCopy(carry, 0, buffer, totalRead, carry.Length);

                bool atFloor = offset <= floor;
                List<(int Start, int Length)> lines = SplitLines(buffer);
                int firstSearchIndex = atFloor ? 0 : 1;
                for (int index = lines.Count - 1; index >= firstSearchIndex; index--)
                {
                    (int lineStart, int lineLength) = lines[index];
                    ReadOnlySpan<byte> line = buffer.AsSpan(lineStart, lineLength);
                    if (line.IndexOf(needleBytes) < 0)
                    {
                        continue;
                    }

                    string candidate;
                    try
                    {
                        candidate = StrictUtf8.GetString(line);
                    }
                    catch (DecoderFallbackException)
                    {
                        return null;
                    }

                    if (acceptLine(candidate))
                    {
                        return candidate;
                    }
                }

                if (atFloor)
                {
                    return null;
                }

                (int headStart, int headLength) = lines[0];
                carry = buffer.AsSpan(headStart, headLength).ToArray();
            }
        }
        catch (Exception exception) when (exception is IOException
                                          or UnauthorizedAccessException
                                          or System.Security.SecurityException
                                          or ArgumentException
                                          or NotSupportedException)
        {
            return null;
        }

        return null;
    }

    private static List<(int Start, int Length)> SplitLines(byte[] buffer)
    {
        List<(int Start, int Length)> lines = [];
        int start = 0;
        for (int index = 0; index < buffer.Length; index++)
        {
            if (buffer[index] != (byte)'\n')
            {
                continue;
            }

            lines.Add((start, index - start));
            start = index + 1;
        }

        lines.Add((start, buffer.Length - start));
        return lines;
    }
}
