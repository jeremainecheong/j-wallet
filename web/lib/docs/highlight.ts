// A small highlighter for the docs' samples. Shades of one colour only: the
// site has no hue, so weight and brightness tell the parts of a line apart.
export type TokenKind = "comment" | "string" | "keyword" | "number" | "plain";
export type Token = { kind: TokenKind; text: string };

const KEYWORDS: Record<string, string> = {
  typescript: "import|from|const|let|await|async|function|return|if|else|for|of|new|try|catch|throw|switch|case|break|instanceof|export|type|default",
  python: "import|from|def|return|if|else|elif|for|in|not|try|except|raise|with|as|and|or|None|True|False|class",
  ruby: "require|def|end|return|if|else|unless|do|begin|rescue|raise|class|module|nil|true|false|when|case|puts",
  bash: "curl|make|npm|pip|gem|uv|docker|export|cd|node|bundle",
  json: "true|false|null",
};

const COMMENT: Record<string, string> = { typescript: "//[^\\n]*", python: "#[^\\n]*", ruby: "#[^\\n]*", bash: "(?<=^|\\s)#[^\\n]*", json: "(?!)" };

export function highlight(code: string, language: string): Token[] {
  const lang = language === "curl" ? "bash" : language;
  const keywords = KEYWORDS[lang];
  if (!keywords) return [{ kind: "plain", text: code }];
  const pattern = new RegExp(
    [
      `(?<comment>${COMMENT[lang]})`,
      "(?<string>\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'|`(?:\\\\.|[^`\\\\])*`)",
      `(?<keyword>(?<![\\w.$-])(?:${keywords})(?![\\w:-]))`,
      "(?<number>(?<![\\w.-])\\d[\\d_.]*(?![\\w-]))",
    ].join("|"),
    "gm",
  );
  const tokens: Token[] = [];
  let at = 0;
  for (const match of code.matchAll(pattern)) {
    if (match.index > at) tokens.push({ kind: "plain", text: code.slice(at, match.index) });
    const [kind] = Object.entries(match.groups!).find(([, text]) => text !== undefined)!;
    tokens.push({ kind: kind as TokenKind, text: match[0] });
    at = match.index + match[0].length;
  }
  if (at < code.length) tokens.push({ kind: "plain", text: code.slice(at) });
  return tokens;
}
