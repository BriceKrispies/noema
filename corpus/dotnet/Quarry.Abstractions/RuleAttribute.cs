namespace Quarry.Abstractions;

[AttributeUsage(AttributeTargets.Class, Inherited = false, AllowMultiple = false)]
public sealed class RuleAttribute(string name) : Attribute
{
    public string Name { get; } = name;
}
