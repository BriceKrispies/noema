// Zips a CSV with fflate's ES module build.
import { strToU8, zipSync } from "fflate";

export function zipCsv(fileName: string, rows: ReadonlyArray<ReadonlyArray<string | number>>): Blob {
  const csv =
    rows.map((row) => row.map((cell) => `"${String(cell).replace(/"/g, '""')}"`).join(",")).join("\r\n") +
    "\r\n";
  const zipped = zipSync({ [fileName]: strToU8(csv) });
  return new Blob([zipped], { type: "application/zip" });
}
