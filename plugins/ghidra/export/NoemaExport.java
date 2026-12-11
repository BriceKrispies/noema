// The Noema exporter (WG-6578): writes the format of plugins/ghidra/FORMAT.md, `GPX2`, for the program Ghidra has
// analyzed.  Raw P-code is exported per instruction and the file-backed bytes of every memory block as SECTIONDATA
// (WG-6660); functions, references, imports and symbols are claims.  Nothing from the decompiler, no recovered type
// and no high P-code is exported.  The output depends only on the binary and the pinned options: functions in address
// order, instructions in address order, every set sorted.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.address.AddressSetView;
import ghidra.program.model.listing.Function;
import ghidra.program.model.listing.FunctionIterator;
import ghidra.program.model.listing.Instruction;
import ghidra.program.model.listing.InstructionIterator;
import ghidra.program.model.mem.MemoryBlock;
import ghidra.program.model.mem.MemoryBlockSourceInfo;
import ghidra.program.database.mem.FileBytes;
import ghidra.program.model.pcode.PcodeOp;
import ghidra.program.model.pcode.Varnode;
import ghidra.program.model.symbol.ExternalLocation;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.Symbol;
import ghidra.program.model.symbol.SymbolIterator;
import ghidra.framework.options.Options;
import java.io.BufferedWriter;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;

public class NoemaExport extends GhidraScript {
    private final StringBuilder w = new StringBuilder(1 << 26);

    private static String esc(String s) {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '.'
                || c == '$' || c == '@' || c == '?' || c == '-' || c == ':' || c == '<' || c == '>') {
                b.append(c);
            } else {
                b.append(String.format("%%%02x", (int) (c & 0xff)));
                if (c > 0xff) b.append(String.format("%%%02x", (int) (c >> 8)));
            }
        }
        return b.length() == 0 ? "%" : b.toString();
    }

    private static String hex(long v) { return Long.toHexString(v); }

    private String vn(Varnode v) {
        if (v == null) return "-";
        String sp = v.getAddress().getAddressSpace().getName();
        String tag;
        switch (sp) {
            case "const": tag = "C"; break;
            case "register": tag = "R"; break;
            case "unique": tag = "U"; break;
            case "ram": tag = "M"; break;
            default: tag = "S" + esc(sp) + "="; break;
        }
        return tag + hex(v.getOffset()) + "." + v.getSize();
    }

    private void line(String s) { w.append(s).append((char) 10); }

    // The file-backed bytes of one memory block, lowercase hex (WG-6660): the original bytes of its
    // FileBytes-backed source segments, in address order (`-` when it has none).  For a PE section the loader
    // maps the section's raw data as one such segment starting at the block start, of the raw size (aligned as
    // the loader aligns it); the rest of the block's virtual size is a zero-fill segment the loader joins in,
    // and uninitialised segments have no bytes at all: neither is emitted, so no byte is invented.  A
    // file-backed segment that does not continue the block's file-backed prefix aborts the export rather than
    // emitting bytes at the wrong addresses.
    private String sectionDataHex(MemoryBlock b) throws Exception {
        List<MemoryBlockSourceInfo> infos = new ArrayList<>(b.getSourceInfos());
        infos.sort(Comparator.comparingLong((MemoryBlockSourceInfo i) -> i.getMinAddress().getOffset()));
        StringBuilder hb = new StringBuilder();
        long expect = b.getStart().getOffset();
        for (MemoryBlockSourceInfo info : infos) {
            Optional<FileBytes> fb = info.getFileBytes();
            if (fb.isEmpty()) continue;
            long minOff = info.getMinAddress().getOffset();
            if (minOff != expect) {
                throw new IllegalStateException("SECTIONDATA for block " + b.getName() + ": file-backed segment at "
                    + Long.toHexString(minOff) + ", expected " + Long.toHexString(expect));
            }
            long len = info.getLength();
            long fileOff = info.getFileBytesOffset();
            FileBytes bytes = fb.get();
            if (len < 0 || len > Integer.MAX_VALUE || fileOff < 0 || fileOff + len > bytes.getSize()) {
                throw new IllegalStateException("SECTIONDATA for block " + b.getName() + ": segment length "
                    + len + " at file offset " + fileOff + " outside its file bytes of size " + bytes.getSize());
            }
            byte[] buf = new byte[(int) len];
            int got = 0;
            while (got < len) {
                int n = bytes.getOriginalBytes(fileOff + got, buf, got, (int) (len - got));
                if (n <= 0) {
                    throw new IllegalStateException("SECTIONDATA for block " + b.getName()
                        + ": short read at file offset " + (fileOff + got));
                }
                got += n;
            }
            for (byte x : buf) hb.append(String.format("%02x", x & 0xff));
            expect += len;
        }
        return hb.length() == 0 ? "-" : hb.toString();
    }

    @Override
    protected void run() throws Exception {
        String[] args = getScriptArgs();
        File out = new File(args[0]);
        line("GPX2");
        line("TOOL ghidra " + ghidra.framework.Application.getApplicationVersion());
        line("LANG " + esc(currentProgram.getLanguageID().getIdAsString()) + " "
            + esc(currentProgram.getCompilerSpec().getCompilerSpecID().getIdAsString()));
        Options po = currentProgram.getOptions(ghidra.program.model.listing.Program.ANALYSIS_PROPERTIES);
        List<String> names = new ArrayList<>(po.getOptionNames());
        Collections.sort(names);
        for (String n : names) {
            if (po.getType(n) == ghidra.framework.options.OptionType.BOOLEAN_TYPE) {
                line("OPTION " + esc(n) + " " + (po.getBoolean(n, false) ? "1" : "0"));
            }
        }
        int nuser = currentProgram.getLanguage().getNumberOfUserDefinedOpNames();
        for (int i = 0; i < nuser; i++) {
            line("USEROP " + i + " " + esc(currentProgram.getLanguage().getUserDefinedOpName(i)));
        }
        line("BINARY " + currentProgram.getExecutableSHA256() + " " + hex(currentProgram.getImageBase().getOffset()));
        List<MemoryBlock> blocks = new ArrayList<>();
        for (MemoryBlock b : currentProgram.getMemory().getBlocks()) {
            if (b.isOverlay() || !b.isInitialized() && !b.isExecute()) {
                // uninitialised blocks are still listed: they are part of the image
            }
            blocks.add(b);
            line("SECTION " + esc(b.getName()) + " " + hex(b.getStart().getOffset()) + " " + hex(b.getSize()) + " "
                + (b.isRead() ? "r" : "-") + (b.isWrite() ? "w" : "-") + (b.isExecute() ? "x" : "-") + " "
                + (b.isInitialized() ? "i" : "u"));
        }
        // one SECTIONDATA record per SECTION line, in the same order (WG-6660)
        for (int i = 0; i < blocks.size(); i++) {
            line("SECTIONDATA " + i + " " + sectionDataHex(blocks.get(i)));
        }
        // imports: the external locations and the thunk-like import-table symbols
        List<String> imports = new ArrayList<>();
        SymbolIterator si = currentProgram.getSymbolTable().getExternalSymbols();
        while (si.hasNext()) {
            Symbol s = si.next();
            ExternalLocation el = currentProgram.getExternalManager().getExternalLocation(s);
            String lib = el == null ? "?" : el.getLibraryName();
            Address ea = el == null ? null : el.getAddress();
            imports.add(esc(lib) + " " + esc(s.getName()) + " " + (ea == null ? "-" : hex(ea.getOffset())));
        }
        Collections.sort(imports);
        for (String s : imports) line("IMPORT " + s);
        // symbols: primary labels at function entries and import-table slots, as the loader or analysis names them
        FunctionIterator fi0 = currentProgram.getFunctionManager().getFunctions(true);
        int nfun = 0;
        while (fi0.hasNext()) { fi0.next(); nfun++; }
        line("FUNCTIONS " + nfun);
        FunctionIterator fi = currentProgram.getFunctionManager().getFunctions(true);
        while (fi.hasNext()) {
            Function f = fi.next();
            AddressSetView body = f.getBody();
            if (f.isExternal()) continue;
            line("F " + hex(f.getEntryPoint().getOffset()) + " " + esc(f.getName()) + " "
                + (f.isThunk() ? "t" : "-") + " " + hex(body.getNumAddresses()));
            InstructionIterator ii = currentProgram.getListing().getInstructions(body, true);
            while (ii.hasNext()) {
                Instruction in = ii.next();
                StringBuilder hb = new StringBuilder();
                for (byte x : in.getBytes()) hb.append(String.format("%02x", x & 0xff));
                line("I " + hex(in.getAddress().getOffset()) + " " + in.getLength() + " " + hb);
                Reference[] refs = in.getReferencesFrom();
                List<String> rs = new ArrayList<>();
                for (Reference r : refs) {
                    rs.add((r.isMemoryReference() ? hex(r.getToAddress().getOffset()) : "x") + " "
                        + esc(r.getReferenceType().getName()));
                }
                Collections.sort(rs);
                for (String r : rs) line("X " + r);
                for (PcodeOp op : in.getPcode(false)) {
                    StringBuilder b = new StringBuilder("O ");
                    b.append(op.getMnemonic()).append(' ').append(vn(op.getOutput()));
                    for (Varnode v : op.getInputs()) b.append(' ').append(vn(v));
                    line(b.toString());
                }
            }
            line("E");
        }
        // the digest covers every byte before the DIGEST line: an integrity check of the text, not authenticity
        byte[] body = w.toString().getBytes(StandardCharsets.US_ASCII);
        java.security.MessageDigest md = java.security.MessageDigest.getInstance("SHA-256");
        StringBuilder dh = new StringBuilder();
        for (byte x : md.digest(body)) dh.append(String.format("%02x", x & 0xff));
        try (FileOutputStream fo = new FileOutputStream(out)) {
            fo.write(body);
            fo.write(("DIGEST " + dh + (char) 10 + "END" + (char) 10).getBytes(StandardCharsets.US_ASCII));
        }
        println("NOEMA-EXPORT functions=" + nfun);
    }
}
