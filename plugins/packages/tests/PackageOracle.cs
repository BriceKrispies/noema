// WG-7085. Package cases name an exact exported API. No case supplies executable
// code, SQL, a reflection target, a path, or a canned package answer.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.Json;
using Dapper;
using Microsoft.AspNetCore.Http;
using Microsoft.Data.Sqlite;
using Newtonsoft.Json;
using Quarry.Service.Reports;

namespace NoemaCsExport
{
    internal static partial class Program
    {
        private static readonly UTF8Encoding PackageUtf8 = new(false, true);

        private static string PackageHex(string text) =>
            Convert.ToHexString(PackageUtf8.GetBytes(text)).ToLowerInvariant();

        private static void RequirePackage(Type type, string name, string version)
        {
            var assembly = type.Assembly;
            var actual = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
            if (assembly.GetName().Name != name || actual?.Split('+')[0] != version)
                throw new InvalidDataException("Unexpected package assembly: " + assembly.FullName + " " + actual);
        }

        static partial void ObservePackage(string[] lines, string outPath, ref bool complete)
        {
            if (lines.Length < 2) throw new InvalidDataException("Missing package cases");
            Func<string, string> observe;
            switch (lines[0])
            {
                case "#package M:Newtonsoft.Json.JsonConvert.SerializeObject(System.Object,Newtonsoft.Json.JsonSerializerSettings)":
                    RequirePackage(typeof(JsonConvert), "Newtonsoft.Json", "13.0.3");
                    var field = typeof(UtilizationReport).GetField("Settings",
                        BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.DeclaredOnly);
                    if (field == null || !field.IsInitOnly || field.FieldType != typeof(JsonSerializerSettings) ||
                        field.GetValue(null) is not JsonSerializerSettings settings)
                        throw new InvalidDataException("Missing report serializer settings");
                    observe = input => ObserveJson(PackageRows(input), settings);
                    break;
                case "#package M:Dapper.SqlMapper.QueryAsync``1(System.Data.IDbConnection,System.String,System.Object,System.Data.IDbTransaction,System.Nullable{System.Int32},System.Nullable{System.Data.CommandType})":
                    RequirePackage(typeof(SqlMapper), "Dapper", "2.1.66");
                    ApplyMappingStartup();
                    observe = input => ObserveQuery(PackageRows(input));
                    break;
                case "#package M:Microsoft.AspNetCore.Http.Results.StatusCode(System.Int32)":
                    RequirePackage(typeof(Results), "Microsoft.AspNetCore.Http.Results", "10.0.8");
                    observe = ObserveStatus;
                    break;
                default:
                    throw new InvalidDataException("Unknown or misplaced package header");
            }

            var seen = new HashSet<string>(StringComparer.Ordinal);
            var output = new StringBuilder();
            foreach (var line in lines.Skip(1))
            {
                var f = line.Split('\t');
                if (f.Length != 2 || f[0].Length == 0 || !seen.Add(f[0]) ||
                    !f[0].All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '.' or '-'))
                    throw new InvalidDataException("Malformed or duplicate package case");
                // Exactly one encoded result per input. No driver or package
                // exception is converted into a successful observation.
                output.Append(f[0]).Append("\ts:").Append(PackageHex(observe(f[1]))).Append('\n');
            }
            File.WriteAllText(outPath, output.ToString(), PackageUtf8);
            Console.WriteLine("agreed " + outPath);
            complete = true;
        }

        private static long PackageNumber(string text)
        {
            if (!long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var n) ||
                n.ToString(CultureInfo.InvariantCulture) != text)
                throw new InvalidDataException("Invalid package integer");
            return n;
        }

        private static List<UtilizationRow> PackageRows(string text)
        {
            var rows = new List<UtilizationRow>();
            if (text == "-") return rows;
            foreach (var item in text.Split(';'))
            {
                var f = item.Split(',');
                if (f.Length != 4) throw new InvalidDataException("Invalid utilization row");
                var name = f[1] == "-" ? null : PackageUtf8.GetString(Convert.FromHexString(f[1]));
                if (name != null && PackageHex(name) != f[1])
                    throw new InvalidDataException("Noncanonical utilization name");
                rows.Add(new UtilizationRow
                {
                    ToolId = PackageNumber(f[0]), Name = name,
                    Reservations = PackageNumber(f[2]), Minutes = PackageNumber(f[3])
                });
            }
            return rows;
        }

        private static string ObserveJson(List<UtilizationRow> rows, JsonSerializerSettings settings)
        {
            var text = JsonConvert.SerializeObject((object)rows, settings);
            // Check structure independently, preserving the exact Newtonsoft bytes.
            using var parsed = JsonDocument.Parse(text);
            if (parsed.RootElement.ValueKind != JsonValueKind.Array || parsed.RootElement.GetArrayLength() != rows.Count)
                throw new InvalidDataException("Wrong JSON row count");
            foreach (var row in parsed.RootElement.EnumerateArray())
            {
                if (row.ValueKind != JsonValueKind.Object ||
                    row.EnumerateObject().Select(p => p.Name).Distinct(StringComparer.Ordinal).Count() != 4 ||
                    row.EnumerateObject().Count() != 4)
                    throw new InvalidDataException("Malformed report object");
            }
            return text;
        }

        private static void ApplyMappingStartup()
        {
            // Read exactly the setting from Quarry's exported startup. Never
            // dispatch arbitrary property setters from a package case.
            var prefix = "startup\t" + Hex("P:Dapper.DefaultTypeMap.MatchNamesWithUnderscores") + "\t";
            var setting = File.ReadLines(Path.Combine(AppContext.BaseDirectory, "export.nsem"), PackageUtf8)
                .Single(line => line.StartsWith(prefix, StringComparison.Ordinal)).Split('\t');
            if (setting.Length != 9 || setting[2] != Hex("bool") || setting[4] != Hex("Quarry.Service/Program.cs") ||
                (setting[3] != Hex("True") && setting[3] != Hex("False")))
                throw new InvalidDataException("Invalid Dapper startup setting");
            DefaultTypeMap.MatchNamesWithUnderscores = setting[3] == Hex("True");
        }

        private static string ObserveQuery(List<UtilizationRow> rows)
        {
            using var connection = new SqliteConnection("Data Source=:memory:;Pooling=False");
            connection.Open();
            using var insert = connection.CreateCommand();
            insert.CommandText = "CREATE TABLE fixture (id INTEGER, label TEXT, total INTEGER, duration INTEGER)";
            insert.ExecuteNonQuery();
            insert.CommandText = "INSERT INTO fixture VALUES ($id, $label, $total, $duration)";
            foreach (var row in rows)
            {
                insert.Parameters.Clear();
                insert.Parameters.AddWithValue("$id", row.ToolId);
                insert.Parameters.AddWithValue("$label", (object)row.Name ?? DBNull.Value);
                insert.Parameters.AddWithValue("$total", row.Reservations);
                insert.Parameters.AddWithValue("$duration", row.Minutes);
                if (insert.ExecuteNonQuery() != 1) throw new InvalidDataException("Missing fixture row");
            }

            // Exercise Dapper's member mapping by permuting columns, changing
            // case and requiring the startup setting for tool_id -> ToolId.
            const string sql = "SELECT duration AS minutes, id AS tool_id, label AS NAME, total AS reservations " +
                               "FROM fixture ORDER BY rowid";
            var actual = SqlMapper.QueryAsync<UtilizationRow>(connection, sql, (object)null, null, null, null)
                .GetAwaiter().GetResult().ToList();
            if (actual.Count != rows.Count) throw new InvalidDataException("Wrong Dapper row count");
            return string.Join(";", actual.Select(row => string.Join(",",
                row.ToolId.ToString(CultureInfo.InvariantCulture),
                row.Name == null ? "-" : PackageHex(row.Name),
                row.Reservations.ToString(CultureInfo.InvariantCulture),
                row.Minutes.ToString(CultureInfo.InvariantCulture))));
        }

        private static string ObserveStatus(string input)
        {
            var result = Results.StatusCode(checked((int)PackageNumber(input)));
            if (result is not IStatusCodeHttpResult status || status.StatusCode is not int code)
                throw new InvalidDataException("Missing HTTP status result");
            return code.ToString(CultureInfo.InvariantCulture);
        }
    }
}
