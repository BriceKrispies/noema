using System.Reflection;
using System.Text;
// Loads the built Quarry.Service.dll and calls its own FeeNative (the P/Invoke the service uses) over the sweep.
var asm = Assembly.LoadFrom(args[0]);
var t = asm.GetType("Quarry.Service.Native.FeeNative")!;
t.GetMethod("Install")!.Invoke(null, null);
var quote = t.GetMethod("Quote")!;
var version = t.GetMethod("VersionOrNull")!.Invoke(null, null);
var sb = new StringBuilder();
for (uint c = 0; c < 5; c++) for (uint ti = 0; ti < 4; ti++) for (uint f = 0; f < 5; f++) for (uint m = 0; m < 1442; m++)
{
    var r = (long)quote.Invoke(null, new object[] { c, m, ti, f })!;
    sb.Append("0 ").Append(c).Append(' ').Append(m).Append(' ').Append(ti).Append(' ').Append(f).Append(" => ").Append(r).Append('\n');
}
File.WriteAllText(args[1], sb.ToString());
Console.WriteLine("version " + version + " done");
