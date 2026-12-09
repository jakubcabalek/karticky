/* global __dirname */
// Writes the Swift copy of the keyword glossary (keywords.ts → KeywordGlossary.swift).
// keywords.ts stays the source of truth; the Swift logic (Keywords.swift) is checked against
// the fixtures, this keeps the texts identical.
//
//   node scripts/swift-keywords.cjs           writes the Swift file
//   node scripts/swift-keywords.cjs --check   fails when the committed file is out of date
const { readFileSync, writeFileSync } = require('node:fs');
const { join } = require('node:path');
const { runInNewContext } = require('node:vm');

const ROOT = join(__dirname, '..');
const OUT = join(ROOT, 'swift/KartickyCore/Sources/KartickyCore/Keywords/KeywordGlossary.swift');
const source = readFileSync(join(ROOT, 'keywords.ts'), 'utf8');

/** The object literal assigned to `const <name>` (plain strings only, so it can be evaluated). */
const objectLiteral = name => {
  const start = source.indexOf('{', source.indexOf('=', source.indexOf(`const ${name}`)));
  let depth = 0;
  for (let index = start; index < source.length; index++) {
    if (source[index] === '{') depth++;
    if (source[index] === '}' && --depth === 0) return runInNewContext(`(${source.slice(start, index + 1)})`);
  }
  throw new Error(`${name} not found in keywords.ts`);
};

const swiftString = text => JSON.stringify(text);
const rows = (object, indent) => Object.entries(object).map(([key, value]) => `${indent}(${swiftString(key)}, ${swiftString(value)}),`).join('\n');

const output = `import Foundation

// Port keywords.ts („Co karta umí“): krátká česká vysvětlení klíčových slov a herních pojmů.
// VYGENEROVÁNO z keywords.ts skriptem scripts/swift-keywords.cjs, needitovat ručně.
// Vysvětlení se hledají v anglickém Oracle textu, takže fungují i pro italské a německé karty.

public struct KeywordExplanation: Hashable, Sendable {
    public var term: String
    public var text: String
}

enum Keywords {
    /// Pořadí je důležité: stejné jako v TypeScriptu (pořadí hledání v textu).
    static let glossary: [(key: String, text: String)] = [
${rows(objectLiteral('GLOSSARY'), '        ')}
    ]

    static let aliases: [(alias: String, key: String)] = [
${rows(objectLiteral('ALIASES'), '        ')}
    ]
}
`;

if (process.argv.includes('--check')) {
  if (readFileSync(OUT, 'utf8') !== output) {
    console.error('KeywordGlossary.swift neodpovídá keywords.ts. Spusť: node scripts/swift-keywords.cjs');
    process.exit(1);
  }
  console.log('KeywordGlossary.swift odpovídá keywords.ts.');
} else {
  writeFileSync(OUT, output);
  console.log(`Zapsáno ${OUT}`);
}
