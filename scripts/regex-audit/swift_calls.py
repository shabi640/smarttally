"""Small lexical reader for Swift call sites; never executes Swift source."""
from dataclasses import dataclass
import re


@dataclass(frozen=True)
class Call:
    name: str
    start: int
    end: int
    text: str


def code_mask(source: str, literal_sink=None) -> str:
    """Blank comments/string text, preserving executable interpolations."""
    out = list(source)
    string_start = re.compile(r'(#{0,})("""|")')

    def blank(start, end):
        for j in range(start, end):
            if out[j] != '\n':
                out[j] = ' '

    def string(index, hashes, quote):
        start = index
        opening = len(hashes) + len(quote)
        blank(index, index + opening)
        index += opening
        terminator = quote + hashes
        escape = '\\' + hashes
        while index < len(source):
            if source.startswith(escape + '(', index):
                blank(index, index + len(escape) + 1)
                index = code(index + len(escape) + 1, 1)
                blank(index - 1, index)
            elif source.startswith(escape, index):
                end = min(len(source), index + len(escape) + 1)
                blank(index, end)
                index = end
            elif source.startswith(terminator, index):
                blank(index, index + len(terminator))
                index += len(terminator)
                break
            else:
                blank(index, index + 1)
                index += 1
        if literal_sink is not None:
            literal_sink.append(source[start:index])
        return index

    def code(index, parens=0):
        while index < len(source):
            start = index
            if source.startswith('//', index):
                index = source.find('\n', index)
                if index < 0:
                    index = len(source)
                blank(start, index)
            elif source.startswith('/*', index):
                index += 2
                depth = 1
                while index < len(source) and depth:
                    if source.startswith('/*', index):
                        depth += 1
                        index += 2
                    elif source.startswith('*/', index):
                        depth -= 1
                        index += 2
                    else:
                        index += 1
                blank(start, index)
            else:
                match = string_start.match(source, index)
                if match:
                    index = string(index, *match.groups())
                    continue
                if parens:
                    if source[index] == '(':
                        parens += 1
                    elif source[index] == ')':
                        parens -= 1
                        if parens == 0:
                            return index + 1
                index += 1
        return index

    code(0)
    return ''.join(out)


def calls(source: str, names=('range', 'replacingOccurrences')) -> list[Call]:
    mask = code_mask(source)
    result = []
    pattern = r'\.\s*(' + '|'.join(map(re.escape, names)) + r')\s*\('
    for match in re.finditer(pattern, mask):
        opening = match.end() - 1
        level = 1
        end = opening + 1
        while end < len(mask) and level:
            if mask[end] == '(':
                level += 1
            elif mask[end] == ')':
                level -= 1
            end += 1
        if level:
            raise ValueError(f'unclosed call at offset {match.start()}')
        result.append(Call(match.group(1), match.start(1), end,
                           source[match.start(1):end]))
    return result


def regex_calls(source: str, names=('range', 'replacingOccurrences')) -> list[Call]:
    mask = code_mask(source)
    # Also cover the existing NSString helper's `options: options` spelling.
    # Track simple local aliases conservatively across the file; a false positive
    # is preferable to silently accepting a second regex execution path.
    assignments = []
    for assignment in re.finditer(r'\b(?:let|var)\s+(\w+)(?:\s*:[^=\n]+)?\s*=\s*', mask):
        start = assignment.end()
        end = start
        depth = 0
        while end < len(mask):
            ch = mask[end]
            if ch in '([':
                depth += 1
            elif ch in ')]':
                depth -= 1
            if depth <= 0 and ch in '\n;':
                break
            end += 1
        assignments.append((assignment.group(1), mask[start:end]))
    aliases = set()
    for _ in range(len(assignments) + 1):
        old = aliases.copy()
        for name, value in assignments:
            if re.search(r'\.\s*regularExpression\b', value) or any(
                    re.search(r'\b' + re.escape(alias) + r'\b', value) for alias in aliases):
                aliases.add(name)
        if aliases == old:
            break
    result = []
    for call in calls(source, names):
        body = code_mask(call.text)
        if re.search(r'\.\s*regularExpression\b', body) or any(
                re.search(r'\boptions\s*:\s*' + re.escape(alias) + r'\b', body) for alias in aliases):
            result.append(call)
    return result
