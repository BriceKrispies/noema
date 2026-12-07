using System;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;

namespace Quarry.SchemaGen
{
    internal sealed class SqlColumn
    {
        public SqlColumn(string name, string sqlType, bool nullable)
        {
            Name = name;
            SqlType = sqlType;
            Nullable = nullable;
        }

        public string Name { get; }

        public string SqlType { get; }

        public bool Nullable { get; }
    }

    internal sealed class SqlTable
    {
        public SqlTable(string name, IReadOnlyList<SqlColumn> columns)
        {
            Name = name;
            Columns = columns;
        }

        public string Name { get; }

        public IReadOnlyList<SqlColumn> Columns { get; }
    }

    /// <summary>Parses CREATE TABLE statements by hand. Not a SQL parser: it handles what schema.sql uses.</summary>
    internal static class SqlTableParser
    {
        private static readonly Regex CreateTable = new Regex(
            @"CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(\w+)\s*\(",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

        private static readonly Regex Comment = new Regex(@"--[^\r\n]*", RegexOptions.CultureInvariant);

        private static readonly Regex LeadingWord = new Regex(@"^[A-Za-z_][A-Za-z0-9_]*", RegexOptions.CultureInvariant);

        public static List<SqlTable> Parse(string sql)
        {
            var text = Comment.Replace(sql, string.Empty);
            var tables = new List<SqlTable>();
            foreach (Match match in CreateTable.Matches(text))
            {
                var body = ReadBalanced(text, match.Index + match.Length);
                tables.Add(new SqlTable(match.Groups[1].Value, ParseColumns(body)));
            }

            return tables;
        }

        private static string ReadBalanced(string text, int start)
        {
            var depth = 1;
            for (var i = start; i < text.Length; i++)
            {
                var c = text[i];
                if (c == '(')
                {
                    depth++;
                }
                else if (c == ')')
                {
                    depth--;
                    if (depth == 0)
                    {
                        return text.Substring(start, i - start);
                    }
                }
            }

            throw new FormatException("unbalanced parentheses in CREATE TABLE");
        }

        private static List<SqlColumn> ParseColumns(string body)
        {
            var columns = new List<SqlColumn>();
            foreach (var raw in SplitTopLevel(body))
            {
                var definition = raw.Trim();
                if (definition.Length == 0)
                {
                    continue;
                }

                var name = LeadingWord.Match(definition).Value;
                switch (name.ToUpperInvariant())
                {
                    case "PRIMARY":
                    case "UNIQUE":
                    case "FOREIGN":
                    case "CHECK":
                    case "CONSTRAINT":
                        continue;
                }

                var rest = definition.Substring(name.Length).TrimStart();
                var sqlType = LeadingWord.Match(rest).Value.ToUpperInvariant();
                var upper = definition.ToUpperInvariant();
                var notNull = upper.Contains("NOT NULL");
                var primaryKey = upper.Contains("PRIMARY KEY");
                columns.Add(new SqlColumn(name, sqlType, !notNull && !primaryKey));
            }

            return columns;
        }

        private static IEnumerable<string> SplitTopLevel(string body)
        {
            var depth = 0;
            var current = new StringBuilder();
            foreach (var c in body)
            {
                if (c == '(')
                {
                    depth++;
                }
                else if (c == ')')
                {
                    depth--;
                }

                if (c == ',' && depth == 0)
                {
                    yield return current.ToString();
                    current.Clear();
                    continue;
                }

                current.Append(c);
            }

            yield return current.ToString();
        }
    }
}
