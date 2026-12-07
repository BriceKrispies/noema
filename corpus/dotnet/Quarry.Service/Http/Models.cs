namespace Quarry.Service.Http
{
    public sealed record ApiError(string Error, long Code);

    public sealed record QuoteBody(long FeeCents);

    public sealed record RuleResult(string Rule, int Written);
}
