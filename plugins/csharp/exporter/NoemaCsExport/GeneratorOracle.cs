// Run a fresh Roslyn driver for each observation. Paths are AdditionalText
// metadata only. All input text comes from the case, never from those paths.
using System;
using System.Collections.Immutable;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Threading;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.Text;

namespace NoemaCsExport
{
    internal static partial class Program
    {
        private sealed class CaseText : AdditionalText
        {
            public override string Path { get; }
            private readonly SourceText text;

            public CaseText(string pair)
            {
                var fields = pair.Split('=');
                if (fields.Length != 2) throw new InvalidDataException("Expected a path and additional text");
                Path = GeneratorString(fields[0]);
                text = fields[1] == "-" ? null : SourceText.From(GeneratorString(fields[1]), Encoding.UTF8);
            }

            public override SourceText GetText(CancellationToken cancellationToken = default) => text;
        }

        private static string GeneratorString(string hex) =>
            new UTF8Encoding(false, true).GetString(Convert.FromHexString(hex));

        // Only the driver can supply a live production context. Register one
        // output on its single compilation and call the exact bound method.
        private sealed class ProductionProbe : IIncrementalGenerator
        {
            private readonly Action<SourceProductionContext, ImmutableArray<string>> emit;
            private readonly ImmutableArray<string> texts;
            public int Calls { get; private set; }

            public ProductionProbe(MethodInfo method, string payload)
            {
                // A typed delegate propagates the member's exception directly,
                // without MethodInfo.Invoke's TargetInvocationException wrapper.
                emit = method.CreateDelegate<Action<SourceProductionContext, ImmutableArray<string>>>();
                texts = payload == "-" ? ImmutableArray<string>.Empty
                    : payload.Split(',').Select(GeneratorString).ToImmutableArray();
            }

            public void Initialize(IncrementalGeneratorInitializationContext context) =>
                context.RegisterSourceOutput(context.CompilationProvider, (production, _) =>
                {
                    Calls++;
                    emit(production, texts);
                });
        }

        private static readonly Lazy<PortableExecutableReference> OracleCoreLibrary =
            new(() => MetadataReference.CreateFromFile(typeof(object).Assembly.Location));

        private static string RunGeneratorOracle(Type type, string[] target, string[] fields)
        {
            if (type.Assembly.GetName().Name != target[0] || type.FullName != target[1] ||
                type.IsAbstract || type.ContainsGenericParameters || !typeof(IIncrementalGenerator).IsAssignableFrom(type))
                throw new InvalidDataException("Invalid incremental generator target: " + string.Join(" ", target));

            var args = fields.Skip(1).Where(x => x != "h:F.newline=s:0d0a").ToArray();
            IIncrementalGenerator generator;
            var inputs = ImmutableArray<AdditionalText>.Empty;
            if (target.Length == 4 && target[3] == "instance" && args.Length == 1 &&
                args[0].StartsWith("G:", StringComparison.Ordinal))
            {
                // Check which method Roslyn's interface dispatch will really call.
                var initialize = type.GetInterfaceMap(typeof(IIncrementalGenerator)).TargetMethods.Single();
                if (initialize.DeclaringType != type || initialize.Name != target[2] || initialize.IsStatic ||
                    initialize.IsGenericMethod || initialize.ReturnType != typeof(void) ||
                    !initialize.GetParameters().Select(p => p.ParameterType)
                        .SequenceEqual(new[] { typeof(IncrementalGeneratorInitializationContext) }))
                    throw new InvalidDataException("Selected method is not the generator's Initialize implementation");
                var payload = args[0].Substring(2);
                if (payload.Length != 0)
                    inputs = payload.Split('|').Select(x => (AdditionalText)new CaseText(x)).ToImmutableArray();
                generator = (IIncrementalGenerator)ExactConstructor(type).Invoke(Array.Empty<object>());
            }
            else if (target.Length == 3 && args.Length == 2 && args[0] == "g:" &&
                args[1].StartsWith("V:", StringComparison.Ordinal))
            {
                var method = type.GetMethods(BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.DeclaredOnly)
                    .Single(m => m.Name == target[2] && m.IsPrivate && !m.IsGenericMethod && m.ReturnType == typeof(void)
                        && m.GetParameters().Select(p => p.ParameterType)
                            .SequenceEqual(new[] { typeof(SourceProductionContext), typeof(ImmutableArray<string>) }));
                generator = new ProductionProbe(method, args[1].Substring(2));
            }
            else throw new InvalidDataException("Invalid generator invocation: " + string.Join(" ", target));

            var compilation = CSharpCompilation.Create("GeneratorOracle",
                references: new[] { OracleCoreLibrary.Value },
                options: new CSharpCompilationOptions(OutputKind.DynamicallyLinkedLibrary));
            GeneratorDriver driver = CSharpGeneratorDriver.Create(
                ImmutableArray.Create(generator.AsSourceGenerator()), additionalTexts: inputs);
            driver = driver.RunGeneratorsAndUpdateCompilation(compilation, out var output, out var diagnostics);
            var run = driver.GetRunResult().Results.Single();
            if (generator is ProductionProbe probe && probe.Calls != 1)
                throw new InvalidDataException($"Expected one production callback, observed {probe.Calls}", run.Exception);

            // Roslyn reports a failed output callback as CS8785. Only an
            // exception originating in the target assembly is an observed
            // exception. Binding and driver errors must escape.
            static bool ExecutionFailure(ImmutableArray<Diagnostic> ds) =>
                ds.Length == 1 && ds[0].Id == "CS8785" && ds[0].Severity == DiagnosticSeverity.Warning;
            if (run.Exception != null &&
                run.Exception.TargetSite?.Module.Assembly == type.Assembly && run.GeneratedSources.IsEmpty &&
                ExecutionFailure(diagnostics) && ExecutionFailure(run.Diagnostics))
                return "x:" + run.Exception.GetType().Name;
            if (run.Exception != null || !diagnostics.IsEmpty || !run.Diagnostics.IsEmpty)
                throw new InvalidDataException("Generator failed: " +
                    string.Join("; ", diagnostics.Concat(run.Diagnostics).Select(d => d.ToString()).Distinct()), run.Exception);
            var errors = output.GetDiagnostics();
            if (!errors.IsEmpty)
                throw new InvalidDataException("Generated compilation diagnostics: " + string.Join("; ", errors));
            foreach (var source in run.GeneratedSources)
                Events.Add("source " + Hex(source.HintName) + " " + Hex(source.SourceText.ToString()));
            return "n:";
        }
    }
}
