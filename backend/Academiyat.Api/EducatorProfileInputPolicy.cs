namespace Academiyat.Api;

public static class EducatorProfileInputPolicy
{
    public static bool IsValidCountryCode(string? value)
    {
        if (value is null) return true;
        var normalized = value.Trim();
        return normalized.Length == 2
            && normalized.All(character =>
                character is >= 'A' and <= 'Z' or >= 'a' and <= 'z');
    }

    public static bool IsValidSelectionList(
        IReadOnlyList<string>? values, int maximumItems, int maximumItemLength)
    {
        if (values is null || maximumItems < 0 || maximumItemLength <= 0
            || values.Count > maximumItems)
            return false;

        return values.All(value => value is not null && value.Length <= maximumItemLength);
    }
}
