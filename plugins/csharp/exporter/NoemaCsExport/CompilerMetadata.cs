// WG-7085. Compiler-bound metadata for invocation targets and property attributes.
using System;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.IO;
using System.Text;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp.Syntax;

namespace NoemaCsExport
{
    internal static partial class Program
    {
        private delegate void BindInvocation(string owner, int ordinal, IMethodSymbol target, string doc);

        // Preserve Roslyn's attribute order and multiplicity. Named property
        // assignments, nulls and arrays are not positional string constants.
        private static void WritePropertyAttributes(StringBuilder sb, IPropertySymbol property)
        {
            foreach (var attribute in property.GetAttributes())
            {
                var args = attribute.ConstructorArguments;
                if (args.IsDefaultOrEmpty || args[0].Kind != TypedConstantKind.Primitive ||
                    args[0].Value is not string value) continue;
                if (attribute.AttributeClass == null)
                    throw new InvalidDataException("Missing attribute type on " + DocId(property));
                var span = "0\t0\t0\t0";
                if (attribute.ApplicationSyntaxReference?.GetSyntax() is AttributeSyntax syntax &&
                    syntax.ArgumentList?.Arguments.Count > 0 &&
                    syntax.ArgumentList.Arguments[0] is { NameColon: null, NameEquals: null,
                        Expression: LiteralExpressionSyntax literal } && literal.Token.ValueText == value &&
                    literal.SyntaxTree == property.DeclaringSyntaxReferences[0].SyntaxTree)
                    span = Span(literal);
                sb.Append("attribute\t").Append(Hex(DocId(property))).Append('\t')
                  .Append(Hex(attribute.AttributeClass.ToDisplayString())).Append('\t').Append(Hex(value))
                  .Append('\t').Append(span).Append('\n');
            }
        }

        private sealed class ReferenceImages
        {
            private readonly HashSet<string> projects;
            public ReferenceImages(IEnumerable<string> sources) => projects = new HashSet<string>(sources, StringComparer.Ordinal);
            private readonly Dictionary<(string, MetadataReferenceProperties), PortableExecutableReference> byPath = new();
            private readonly Dictionary<MetadataReference, string> hashes = new(ReferenceEqualityComparer.Instance);

            // Share the snapshot across the solution. Hash the same bytes
            // supplied to Roslyn, without reopening a path at observation time.
            public PortableExecutableReference Load(string path, MetadataReferenceProperties properties)
            {
                if (byPath.TryGetValue((path, properties), out var reference)) return reference;
                var bytes = File.ReadAllBytes(path);
                reference = MetadataReference.CreateFromImage(ImmutableArray.CreateRange(bytes), properties, filePath: path);
                hashes.Add(reference, Sha256Hex(bytes));
                byPath.Add((path, properties), reference);
                return reference;
            }

            public void WriteBinding(StringBuilder sb, Compilation compilation, string owner, int ordinal,
                IMethodSymbol target, string doc)
            {
                // Undo receiver reduction before taking the generic declaration.
                var definition = (target.ReducedFrom ?? target).OriginalDefinition;
                var assembly = definition.ContainingAssembly;
                if (SymbolEqualityComparer.Default.Equals(assembly, compilation.Assembly)) return;
                // Cross-project calls to ingested source are already resolved by
                // declaration. A path-dependent build image is not a package.
                if (assembly != null && projects.Contains(assembly.Name)) return;
                if (assembly == null ||
                    compilation.GetMetadataReference(assembly) is not PortableExecutableReference reference ||
                    !hashes.TryGetValue(reference, out var hash) ||
                    !SymbolEqualityComparer.Default.Equals(compilation.GetAssemblyOrModuleSymbol(reference), assembly))
                    throw new InvalidDataException($"No bound PE reference for {owner} operation {ordinal}: {doc}");

                var canonical = definition.GetDocumentationCommentId();
                var file = Path.GetFileName(reference.FilePath);
                if (string.IsNullOrEmpty(file) || string.IsNullOrEmpty(canonical) || target.GetDocumentationCommentId() != doc)
                    throw new InvalidDataException($"Incomplete metadata binding for {owner} operation {ordinal}: {doc}");
                var identity = assembly.Identity;
                sb.Append("binding\t").Append(Hex(owner)).Append('\t').Append(ordinal).Append('\t').Append(Hex(doc))
                  .Append('\t').Append(Hex(identity.Name)).Append('\t').Append(Hex(identity.ToString()))
                  .Append('\t').Append(Hex(file)).Append('\t').Append(hash).Append('\t').Append(Hex(canonical)).Append('\n');
            }
        }
    }
}
