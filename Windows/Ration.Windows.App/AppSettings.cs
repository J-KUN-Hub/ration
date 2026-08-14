using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using Ration.Windows.Core;

namespace Ration.Windows.App;

public sealed class AppSettings
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    public WidgetTheme Theme { get; set; } = WidgetTheme.Original;

    public IconSource IconSource { get; set; } = IconSource.Auto;

    public ProviderVisibility CodexVisibility { get; set; } = ProviderVisibility.Auto;

    public ProviderVisibility ClaudeVisibility { get; set; } = ProviderVisibility.Auto;

    public bool LocalAlertsEnabled { get; set; }

    public bool MiniMode { get; set; }

    public double WindowWidth { get; set; } = 392;

    public double WindowHeight { get; set; } = 560;

    [JsonIgnore]
    public string? LastSaveError { get; private set; }

    [JsonIgnore]
    public static string SettingsPath
    {
        get
        {
            string root = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (string.IsNullOrWhiteSpace(root))
            {
                root = AppContext.BaseDirectory;
            }

            return Path.Combine(root, "Ration", "settings.json");
        }
    }

    public event EventHandler? Changed;

    public static AppSettings Load()
    {
        try
        {
            if (!File.Exists(SettingsPath))
            {
                return new AppSettings();
            }

            string json = File.ReadAllText(SettingsPath);
            return JsonSerializer.Deserialize<AppSettings>(json, JsonOptions) ?? new AppSettings();
        }
        catch (Exception exception) when (exception is IOException
                                          or UnauthorizedAccessException
                                          or JsonException)
        {
            return new AppSettings();
        }
    }

    public ProviderVisibility VisibilityFor(Provider provider) => provider switch
    {
        Provider.Codex => CodexVisibility,
        Provider.Claude => ClaudeVisibility,
        _ => ProviderVisibility.Auto,
    };

    public void Commit()
    {
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
    }

    public void Save()
    {
        string path = SettingsPath;
        string temporary = path + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(temporary, JsonSerializer.Serialize(this, JsonOptions));
            File.Move(temporary, path, overwrite: true);
            LastSaveError = null;
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            LastSaveError = exception.Message;
            try
            {
                File.Delete(temporary);
            }
            catch (IOException)
            {
                // The original settings file remains valid.
            }
        }
    }
}
