import Noema
import Noema.Ingest.PluginContract
import Noema.Ingest.Repo
import NoemaShell.GitDir
import NoemaShell.Repo
import Codegen.Code
import Codegen.C
import Codegen.Tail
import Codegen.Text
import Codegen.Backend.Ir
import Codegen.Backend.Lower
import NynPlugin.Mir
import NynPlugin.NmirValue
import NynPlugin.Adapt
import NynPlugin.Import
import NynPlugin.HostTrace
import NynPlugin.CommandGate
import NynPlugin.Lower
import NynPlugin.NMIR
import NynPlugin.NMIRCanon
import NynPlugin.Verdict
import NynPlugin.ShiftCheck
import NynPlugin.Bench
import NynPlugin.Plugin
import NynPlugin.Render
import NynPlugin.FxFile
import NynPlugin.FxBatch
import NynPlugin.FxGpuWire
import NynPlugin.FxGpuRender
import NynPlugin.FxGpuGraph
import NynPlugin.FxGpuDevice
import NynPlugin.FxGpuAgree
import NynPlugin.FxGpuCases
import NynPlugin.FxGpuSubOps
import NynPlugin.FxGpuSubInstance
import NynPlugin.FxGpuSubBodies
import NynPlugin.FxGpuSubmit
import NynPlugin.FxGpuEntry
import NynPlugin.FxDevData
import NynPlugin.FxDevTables
import NynPlugin.FxDevDispatch
import NynPlugin.FxDevStream
import NynPlugin.FxDevSpv
import NynPlugin.FxDevRun
import NynPlugin.FxDevSess
import NynPlugin.FxDevProbe
import Codegen.Spirv
import NynPlugin.SpirvKir
import NynPlugin.SpirvPorts
import NynPlugin.SpirvArena
import NynPlugin.SpirvState
import NynPlugin.SpirvEmit
import NynPlugin.SpirvControl
import NynPlugin.SpirvAccess
import NynPlugin.SpirvDevice
import NynPlugin.SpirvLower
import NynPlugin.SpirvManifest
import RustStore.Model
import RustMir.Blob
import RustMir.Store
import NynSyntax.Lex
import NynSyntax.Tree
import NynSyntax.Parse
import NynSyntax.Keys
import NynSyntax.Census
import NynStore.Model
import NynStore.Link
import NynStore.Remap
import NynSyntax.Model
import NynSyntax.Codec
import NynSyntax.Print
import NynSyntax.Seed
import RustGraph.Index
import RustGraph.Link
import RustGraph.Layer2
import CsharpExport.Model
import CsharpExport.Layer2
import SyntaxLang.All
import SqlDialect.Dump
import SqlDialect.Schema
import SqlDialect.Seeds
import SqlDialect.Loader
import SqlDialect.Ini
import SqlDialect.Tree
import SqlDialect.Links
import SqlDialect.Dialect
import DataFormats.Value
import DataFormats.Json
import DataFormats.Toml
import DataFormats.Yaml
import DataFormats.Ini
import DataFormats.Xml
import DataFormats.Sln
import PythonPlugin.Blob
import PythonPlugin.Ast
import PythonPlugin.Translate
import PythonPlugin.Module
import PythonPlugin.Agree
import PythonPlugin.Census
import PythonPlugin.Link
import PythonPlugin.Layer2
import NynPlugin.NmirObjects
import NynStore.Layer2
import TypeScriptPlugin.Export
import TypeScriptPlugin.Census
import TypeScriptPlugin.Layer2
import TypeScriptPlugin.NumStr
import TypeScriptPlugin.JsNum
import TypeScriptPlugin.JsTree
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsTranslate
import TypeScriptPlugin.JsCensus
import TypeScriptPlugin.JsAgree

/-!
# Audit roots (WG-6273)

Imports every audited module of the plugin and of the code generator, so that `noema-audit`, which
imports this module, loads them.  The audit's completeness rule fails if a source file under
`Noema/`, `codegen/Codegen/` or `plugins/nyn/NynPlugin/` is not reachable from here or from `Noema`,
except the executable roots (`NynPlugin.Main`, `NynPlugin.NmirTestMain`, `NynPlugin.RenderTest`),
which define `main` and cannot be imported beside the audit's own `main`.

This module is never imported by `Noema` or by the program executables.
-/
