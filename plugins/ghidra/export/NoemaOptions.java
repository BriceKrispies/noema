// The pinned analysis options of the Noema exporter (WG-6578), run as a pre-script of AnalyzeHeadless.
// It switches off the analyzers that only add annotations (decompiler-based parameter and switch recovery, stack
// variables, strings, media, demangling, function-ID signatures) and keeps the ones that decide which bytes are code
// and where functions start and end (disassembly, function starts, subroutine references, non-returning functions,
// shared return calls, the PE exception tables, the x86 constant propagation that resolves some indirect calls).
// The resulting option values are written into the export (OPTIONS lines), so the choice is part of the output.
import ghidra.app.script.GhidraScript;
import java.util.Map;

public class NoemaOptions extends GhidraScript {
    @Override
    protected void run() throws Exception {
        String[] off = {
            "Decompiler Parameter ID",
            "Decompiler Switch Analysis",
            "Stack",
            "ASCII Strings",
            "Embedded Media",
            "Demangler GNU",
            "Demangler Microsoft",
            "Function ID",
            "Call-Fixup Installer",
            "DWARF",
            "PDB Universal",
            "Condense Filler Bytes",
            "GCC Exception Handlers",
            "Create Address Tables",
            "Data Reference",
            "Variadic Function Signature Override",
            "Windows x86 PE RTTI Analyzer",
            "Golang Function Name Analyzer",
            "Rust Function Name Analyzer",
        };
        for (String name : off) {
            try {
                setAnalysisOption(currentProgram, name, "false");
            } catch (Exception e) {
                println("option not present: " + name);
            }
        }
    }
}
