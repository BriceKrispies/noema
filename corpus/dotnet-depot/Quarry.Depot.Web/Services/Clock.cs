namespace Quarry.Depot.Web.Services;

public interface IClock
{
    DateTime UtcNow { get; }
}

public sealed class SystemClock : IClock
{
    public DateTime UtcNow => DateTime.UtcNow;
}

public readonly struct Cents : IComparable<Cents>
{
    public Cents(long value) => Value = value;

    public long Value { get; }

    public static Cents operator +(Cents a, Cents b) => new(a.Value + b.Value);

    public static explicit operator long(Cents c) => c.Value;

    public int CompareTo(Cents other) => Value.CompareTo(other.Value);
}

// Registered in Program.cs but never resolved by anything.
public interface IQuoteFormatter
{
    string Format(Cents amount);
}

public sealed class QuoteFormatter : IQuoteFormatter
{
    private readonly string _currency;

    public QuoteFormatter(string currency) => _currency = currency;

    public string Format(Cents amount)
    {
        var cents = (long)amount;
        return $"{cents / 100}.{cents % 100:D2} {_currency}";
    }
}
