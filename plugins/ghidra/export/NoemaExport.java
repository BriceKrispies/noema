// The Noema exporter (WG-6578): writes the format of plugins/ghidra/FORMAT.md, `GPX3`, for the program Ghidra has
// analyzed.  Raw P-code is exported per instruction and the file-backed bytes of every memory block as SECTIONDATA
// (WG-6660); functions, references, imports and symbols are claims.  Nothing from the decompiler, no recovered type
// and no high P-code is exported.  The output depends only on the binary and the pinned options: functions in address
// order, instructions in address order, every set sorted.  After the functions it exports the orphan blocks
// (WG-6664): the maximal contiguous instruction runs in executable, file-backed memory that no exported function
// contains (OB records) - instructions only, claiming no function entry.  Undefined gaps in that memory are
// disassembled on demand first, to a fixpoint (analysis disabled, so no new function is created and no claim
// changes); bytes still holding no instruction after that are padding or data and are exported as no instruction.
import ghidra.app.cmd.disassemble.DisassembleCommand;
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.address.AddressSet;
import ghidra.program.model.address.AddressSetView;
import ghidra.program.model.listing.Function;
import ghidra.program.model.listing.FunctionIterator;
import ghidra.program.model.listing.Data;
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
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.TreeSet;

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

    // One instruction as an I record with its X references and O raw P-code rows (shared by F bodies and OB blocks).
    private void emitInsn(Instruction in) throws Exception {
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

    // Every address an existing listing instruction references (memory references), collected afresh each round
    // below so that references of instructions created by earlier rounds become seeds too.
    private Set<Long> collectRefTargets() {
        Set<Long> refTargets = new HashSet<>();
        InstructionIterator all = currentProgram.getListing().getInstructions(true);
        while (all.hasNext()) {
            for (Reference r : all.next().getReferencesFrom()) {
                if (r.isMemoryReference()) refTargets.add(r.getToAddress().getOffset());
            }
        }
        return refTargets;
    }

    // The first seedable offset in [s, e) of one gap: a leading uniform padding run is not seeded - a run of
    // 0xCC of any length, or of 0x00 of length at least four (content equality to those bytes is the only
    // classification: such a range is padding, named in the complement) - so the seed is the first byte after
    // the run, or -1 when the range is all padding.  Any other byte seeds at s itself.
    private static long segmentStart(byte[] gapBytes, long gapStart, long s, long e) {
        long i = s - gapStart;
        long end = e - gapStart;
        if (i < 0 || i >= end) return -1;
        int b = gapBytes[(int) i] & 0xff;
        if (b == 0xcc) {
            long j = i + 1;
            while (j < end && (gapBytes[(int) j] & 0xff) == 0xcc) j++;
            return j < end ? gapStart + j : -1;
        }
        if (b == 0x00) {
            long j = i + 1;
            while (j < end && gapBytes[(int) j] == 0) j++;
            if (j - i >= 4) return j < end ? gapStart + j : -1;
        }
        return s;
    }

    // The undefined ranges [start, end) within [lo, hiExcl): the bytes of the range no listing instruction covers.
    private List<long[]> undefinedRanges(AddressSet range, long lo, long hiExcl) {
        List<long[]> out = new ArrayList<>();
        long cur = lo;
        InstructionIterator ii = currentProgram.getListing().getInstructions(range, true);
        while (ii.hasNext()) {
            Instruction in = ii.next();
            long a = in.getAddress().getOffset();
            if (a > cur) out.add(new long[] {cur, Math.min(a, hiExcl)});
            long e = a + in.getLength();
            if (e > cur) cur = e;
            if (cur >= hiExcl) break;
        }
        if (cur < hiExcl) out.add(new long[] {cur, hiExcl});
        return out;
    }

    // One seed attempt, restricted to its gap (the caller supplies the gap's AddressSet, bytes and bounds):
    // a seed already inside an instruction is skipped (not only one exactly at an instruction start, so a
    // later seed interior to a stream an earlier seed created cannot disassemble overlapping bytes); a seed
    // at defined data jumps over that data unit to the next seedable offset in the gap.  Returns 1 when an
    // instruction now covers the seed, 0 otherwise.  Each attempted offset is recorded, so no round retries it.
    private int attemptSeed(long seed, byte[] gapBytes, long gapStart, long gapEnd, Address blockStart, long base,
            AddressSet gapSet, Set<Long> attempted) {
        long cur = seed;
        while (!attempted.contains(cur)) {
            attempted.add(cur);
            Address a = blockStart.add(cur - base);
            if (currentProgram.getListing().getInstructionContaining(a) != null) return 0;
            Data d = currentProgram.getListing().getDefinedDataAt(a);
            if (d != null) {
                long nxt = cur + d.getLength();
                if (nxt <= cur || nxt >= gapEnd) return 0;
                long ns = segmentStart(gapBytes, gapStart, nxt, gapEnd);
                if (ns < 0) return 0;
                cur = ns;
                continue;
            }
            try {
                DisassembleCommand cmd = new DisassembleCommand(a, gapSet, true);
                cmd.enableCodeAnalysis(false);
                cmd.applyTo(currentProgram, monitor);
            } catch (RuntimeException e) {
                println("orphan disassembly seed " + Long.toHexString(cur) + " failed: " + e);
            }
            return currentProgram.getListing().getInstructionContaining(a) != null ? 1 : 0;
        }
        return 0;
    }

    // Disassemble, on demand, the undefined gaps of every executable block's file-backed range (WG-6664, WG-6664
    // phase 2): the bytes with no listing instruction at all, which the analysis left undisassembled (among them
    // the switch case bodies that are reachable only through a jump table).  Seeding is to a fixpoint.  A
    // flow-following stream seeded at a gap start stops at the first unconditional transfer out of its own
    // fallthrough (a jump or a return), leaving the following bytes - the next case body, reached in the binary
    // only as that fallthrough - undefined although their start is a known instruction boundary (the end of the
    // stream, or the gap start); the drain below therefore reseeds the start of every still-undefined segment of
    // the gap, and whole rounds repeat with reference targets collected afresh (references of instructions the
    // earlier rounds created are seeds too), until a round creates nothing.  A segment that is all padding (see
    // segmentStart) is never seeded and stays in the complement.  Only when the basic fixpoint has stagnated
    // does one aligned phase also seed every 16-byte-aligned address in a remaining gap whose byte is neither
    // 0xCC nor 0x00, after which the basic rounds run again.  Every seed is disassembled restricted to its gap
    // with flow following and code analysis disabled, in address order: instructions are created, but no
    // function and no other claim is, so the exported FUNCTIONS/F records are exactly the analysis's; bytes no
    // seed disassembles remain without an instruction - padding or data - and are exported as none.  Runs in one
    // transaction of its own, seeds and rounds sorted, so the result is deterministic.
    private void disassembleUndefinedGaps(List<MemoryBlock> blocks, List<Long> fileLens) throws Exception {
        int tx = currentProgram.startTransaction("Noema orphan disassembly");
        int totalCreated = 0;
        try {
            for (int phase = 0; phase < 3; phase++) {
                boolean useAligned = phase == 1;
            for (int round = 0; round < 8; round++) {
                Set<Long> refTargets = collectRefTargets();
                int created = 0;
                for (int bi = 0; bi < blocks.size(); bi++) {
                    MemoryBlock b = blocks.get(bi);
                    long fl = fileLens.get(bi);
                    if (b.isOverlay() || !b.isExecute() || fl <= 0) continue;
                    Address start = b.getStart();
                    long base = start.getOffset();
                    long endExcl = base + fl;
                    AddressSet range = new AddressSet(start, start.add(fl - 1));
                    for (long[] gap : undefinedRanges(range, base, endExcl)) {
                        long gapLen = gap[1] - gap[0];
                        if (gapLen <= 0 || gapLen > Integer.MAX_VALUE) continue;
                        byte[] gapBytes = new byte[(int) gapLen];
                        currentProgram.getMemory().getBytes(start.add(gap[0] - base), gapBytes);
                        long first = segmentStart(gapBytes, gap[0], gap[0], gap[1]);
                        if (first < 0) continue;
                        AddressSet gapSet = new AddressSet(start.add(gap[0] - base), start.add(gap[1] - base - 1));
                        TreeSet<Long> seeds = new TreeSet<>();
                        seeds.add(first);
                        for (Long t : refTargets) {
                            if (t >= first && t < gap[1]) seeds.add(t);
                        }
                        if (useAligned) {
                            for (long a = (gap[0] + 15) & ~15L; a < gap[1]; a += 16) {
                                int bv = gapBytes[(int) (a - gap[0])] & 0xff;
                                if (bv != 0xcc && bv != 0x00) seeds.add(a);
                            }
                        }
                        Set<Long> attempted = new HashSet<>();
                        for (Long seed : seeds) {
                            created += attemptSeed(seed, gapBytes, gap[0], gap[1], start, base, gapSet, attempted);
                        }
                        for (int drain = 0; drain < gapLen + 2; drain++) {
                            boolean progress = false;
                            for (long[] sub : undefinedRanges(gapSet, gap[0], gap[1])) {
                                long s = segmentStart(gapBytes, gap[0], sub[0], sub[1]);
                                if (s < 0 || attempted.contains(s)) continue;
                                int c = attemptSeed(s, gapBytes, gap[0], gap[1], start, base, gapSet, attempted);
                                created += c;
                                if (c > 0) progress = true;
                            }
                            if (!progress) break;
                        }
                    }
                }
                totalCreated += created;
                if (created == 0) break;
            }
            }
        } catch (Exception e) {
            currentProgram.endTransaction(tx, false);
            throw e;
        }
        currentProgram.endTransaction(tx, true);
        println("NOEMA-ORPHAN-DISASSEMBLY created=" + totalCreated);
    }

    // The orphan blocks (WG-6664): for each executable block's file-backed range, in block-start order, the
    // maximal contiguous runs of listing instructions whose address is in no exported function's body.
    private List<List<Instruction>> orphanBlocks(List<MemoryBlock> blocks, List<Long> fileLens, AddressSet funcUnion)
            throws Exception {
        List<Integer> idx = new ArrayList<>();
        for (int i = 0; i < blocks.size(); i++) {
            MemoryBlock b = blocks.get(i);
            if (!b.isOverlay() && b.isExecute() && fileLens.get(i) > 0) idx.add(i);
        }
        idx.sort(Comparator.comparingLong((Integer i) -> blocks.get(i).getStart().getOffset()));
        List<List<Instruction>> out = new ArrayList<>();
        for (int bi : idx) {
            MemoryBlock b = blocks.get(bi);
            Address start = b.getStart();
            AddressSet range = new AddressSet(start, start.add(fileLens.get(bi) - 1));
            List<Instruction> cur = null;
            long prevEnd = Long.MIN_VALUE;
            InstructionIterator ii = currentProgram.getListing().getInstructions(range, true);
            while (ii.hasNext()) {
                Instruction in = ii.next();
                if (funcUnion.contains(in.getAddress())) {
                    cur = null;
                    prevEnd = Long.MIN_VALUE;
                    continue;
                }
                long a = in.getAddress().getOffset();
                if (cur == null || a != prevEnd) {
                    cur = new ArrayList<>();
                    out.add(cur);
                }
                cur.add(in);
                prevEnd = a + in.getLength();
            }
        }
        return out;
    }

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
        line("GPX3");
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
        // one SECTIONDATA record per SECTION line, in the same order (WG-6660); the file-backed length of each
        // block (its SECTIONDATA byte count) bounds the orphan search in that block (WG-6664)
        List<Long> fileLens = new ArrayList<>();
        for (int i = 0; i < blocks.size(); i++) {
            String sdHex = sectionDataHex(blocks.get(i));
            fileLens.add(sdHex.equals("-") ? 0L : (long) (sdHex.length() / 2));
            line("SECTIONDATA " + i + " " + sdHex);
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
        List<Function> funs = new ArrayList<>();
        AddressSet funcUnion = new AddressSet();
        FunctionIterator fiAll = currentProgram.getFunctionManager().getFunctions(true);
        while (fiAll.hasNext()) {
            Function f = fiAll.next();
            funs.add(f);
            if (!f.isExternal()) funcUnion.add(f.getBody());
        }
        // disassemble the undefined gaps on demand before any F record is written, so an instruction created
        // inside a function body is exported with that function and every other created instruction is an orphan
        // below; no function is created by this (WG-6664)
        disassembleUndefinedGaps(blocks, fileLens);
        int nfun = funs.size();
        line("FUNCTIONS " + nfun);
        for (Function f : funs) {
            AddressSetView body = f.getBody();
            if (f.isExternal()) continue;
            line("F " + hex(f.getEntryPoint().getOffset()) + " " + esc(f.getName()) + " "
                + (f.isThunk() ? "t" : "-") + " " + hex(body.getNumAddresses()));
            InstructionIterator ii = currentProgram.getListing().getInstructions(body, true);
            while (ii.hasNext()) {
                emitInsn(ii.next());
            }
            line("E");
        }
        // orphan blocks (WG-6664): maximal contiguous instruction runs in executable file-backed memory that no
        // exported function contains; ORPHANS and OB records are covered by the DIGEST below
        List<List<Instruction>> orphans = orphanBlocks(blocks, fileLens, funcUnion);
        line("ORPHANS " + orphans.size());
        int nOrphInsns = 0;
        for (List<Instruction> blk : orphans) {
            line("OB " + hex(blk.get(0).getAddress().getOffset()));
            for (Instruction in : blk) {
                emitInsn(in);
                nOrphInsns++;
            }
            line("E");
        }
        println("NOEMA-ORPHANS blocks=" + orphans.size() + " insns=" + nOrphInsns);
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
