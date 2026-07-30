using Ration.Windows.Core;

namespace Ration.Windows.App;

public sealed record TrackedUsage(
    Provider? Provider,
    double? Remaining,
    bool AwaitingResetConfirmation);

public static class TraySelection
{
    public static IReadOnlyList<ProviderUsage> VisibleUsages(
        IEnumerable<ProviderUsage> usages,
        AppSettings settings)
    {
        return usages
            .Where(usage => settings.VisibilityFor(usage.Provider).IsVisible(usage.SourceExists))
            .OrderBy(usage => usage.Provider)
            .ToArray();
    }

    public static TrackedUsage Select(IEnumerable<ProviderUsage> usages, AppSettings settings)
    {
        IReadOnlyList<ProviderUsage> visible = VisibleUsages(usages, settings);
        Provider? pinned = settings.IconSource.Provider();
        if (pinned is Provider pinnedProvider)
        {
            ProviderUsage? pinnedUsage = visible.FirstOrDefault(usage => usage.Provider == pinnedProvider);
            if (pinnedUsage is not null)
            {
                bool pending = pinnedUsage.Windows.Any(window => window.AwaitingResetConfirmation);
                return new TrackedUsage(pinnedProvider, pinnedUsage.RemainingPercent, pending);
            }
        }

        ProviderUsage? awaiting = visible.FirstOrDefault(
            usage => usage.Windows.Any(window => window.AwaitingResetConfirmation));
        if (awaiting is not null)
        {
            return new TrackedUsage(awaiting.Provider, null, true);
        }

        ProviderUsage? tightest = visible
            .Where(usage => usage.RemainingPercent.HasValue)
            .OrderBy(usage => usage.RemainingPercent)
            .FirstOrDefault();
        return tightest is null
            ? new TrackedUsage(null, null, false)
            : new TrackedUsage(tightest.Provider, tightest.RemainingPercent, false);
    }
}
