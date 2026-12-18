use pulldown_cmark::{Event, LinkType, Options, Parser, Tag, TagEnd};
use std::{ops::Range, slice, str};

// These values are shared with native/Core.h.
const TEXT: u8 = 0;
const STRONG: u8 = 1;
const EMPHASIS: u8 = 2;
const STRIKE: u8 = 3;
const CODE: u8 = 4;
const LINK: u8 = 5;
const QUOTE: u8 = 6;
const BLOCK: u8 = 7;
const ITEM: u8 = 8;
const BULLET: u8 = 9;
const OPEN: u8 = 10;
const CLOSE: u8 = 11;
const H1: u8 = 12;

#[derive(Debug)]
struct Span {
    kind: u8,
    range: Range<usize>,
    value: String,
}

impl Span {
    fn new(kind: u8, range: Range<usize>) -> Self {
        Self {
            kind,
            range,
            value: String::new(),
        }
    }

    fn for_tag(tag: &Tag, range: Range<usize>) -> Option<Self> {
        let kind = match tag {
            Tag::Heading { level, .. } => H1 + *level as u8 - 1,
            Tag::Strong => STRONG,
            Tag::Emphasis => EMPHASIS,
            Tag::Strikethrough => STRIKE,
            Tag::BlockQuote(_) => QUOTE,
            Tag::CodeBlock(_) => BLOCK,
            Tag::Item => ITEM,
            Tag::Link { .. } => LINK,
            _ => return None,
        };
        let mut span = Self::new(kind, range);
        if let Tag::Link {
            link_type,
            dest_url,
            ..
        } = tag
        {
            span.value = if *link_type == LinkType::Email {
                format!("mailto:{dest_url}")
            } else {
                dest_url.to_string()
            };
        }
        Some(span)
    }
}

fn parser(s: &str) -> Parser<'_> {
    Parser::new_ext(s, Options::ENABLE_STRIKETHROUGH | Options::ENABLE_TASKLISTS)
}

// Preserve the entire source. Mark paired delimiters separately from the text
// they style, so TextKit can skip them without changing character indices.
fn edit(s: &str) -> Vec<Span> {
    let mut spans = Vec::new();
    let mut link = None;
    let mut previous_end = 0;
    for (event, r) in parser(s).into_offset_iter() {
        let part = &s[r.clone()];
        let mut edge = 0;
        match event {
            Event::Start(tag) => {
                if let Some(span) = Span::for_tag(&tag, r.clone()) {
                    if span.kind == LINK {
                        link = Some(span);
                    } else {
                        spans.push(span);
                    }
                }
                match tag {
                    Tag::Heading { .. } => {
                        let hashes = part.trim_start_matches('#');
                        if hashes.len() < part.len() {
                            let body = hashes.trim_start_matches([' ', '\t']);
                            let start = r.end - body.len();
                            spans.push(Span::new(OPEN, r.start..start));
                            let line = body.trim_end();
                            let tail = line.trim_end_matches('#');
                            if tail.len() < line.len() && tail.ends_with([' ', '\t']) {
                                spans.push(Span::new(
                                    CLOSE,
                                    start + tail.trim_end().len()..start + line.len(),
                                ));
                            }
                        }
                    }
                    Tag::BlockQuote(_) => {
                        let mut pos = r.start;
                        for line in part.split_inclusive('\n') {
                            let trimmed = line.trim_start_matches(' ');
                            if let Some(rest) = trimmed.strip_prefix('>') {
                                let at = pos + line.len() - trimmed.len();
                                spans.push(Span::new(
                                    OPEN,
                                    at..at + 1 + usize::from(rest.starts_with(' ')),
                                ));
                            }
                            pos += line.len();
                        }
                    }
                    Tag::Item if part.starts_with(['-', '*', '+']) => {
                        spans.push(Span::new(BULLET, r.start..r.start + 1));
                    }
                    Tag::Strong => edge = 2,
                    Tag::Emphasis => edge = 1,
                    Tag::Strikethrough => edge = if part.starts_with("~~") { 2 } else { 1 },
                    _ => {}
                }
            }
            Event::End(TagEnd::Link) => {
                // The last child ends before the closing bracket, even with a
                // nested bold label, escaped brackets or parentheses in a URL.
                if let Some(mut span) = link.take() {
                    let start = r.start + 1;
                    if start < previous_end && previous_end < r.end {
                        span.range = start..previous_end;
                        spans.push(span);
                        spans.push(Span::new(OPEN, r.start..start));
                        spans.push(Span::new(CLOSE, previous_end..r.end));
                    }
                }
            }
            Event::Code(_) => {
                spans.push(Span::new(CODE, r.clone()));
                edge = part.bytes().take_while(|&b| b == b'`').count();
            }
            _ => {}
        }
        if edge > 0
            && part.len() >= 2 * edge
            && part.is_char_boundary(edge)
            && part.ends_with(&part[..edge])
        {
            spans.push(Span::new(OPEN, r.start..r.start + edge));
            spans.push(Span::new(CLOSE, r.end - edge..r.end));
        }
        previous_end = r.end;
    }
    spans
}

// Read is a separate, disposable text stream, never a source of document data.
// Use the same parser and styles as Write. No HTML execution or remote loads.
fn read(s: &str) -> (String, Vec<Span>) {
    let mut text = String::new();
    let mut spans = Vec::new();
    let mut stack = Vec::new();
    let mut lists = Vec::new();
    for event in parser(s) {
        match event {
            Event::Start(tag) => {
                if matches!(
                    tag,
                    Tag::Item | Tag::List(_) | Tag::Heading { .. } | Tag::CodeBlock(_)
                ) && !text.is_empty()
                    && !text.ends_with('\n')
                {
                    text.push('\n');
                }
                stack.push(Span::for_tag(&tag, text.len()..text.len()));
                match tag {
                    Tag::List(start) => lists.push(start),
                    Tag::Item => {
                        text.push_str(&"    ".repeat(lists.len().saturating_sub(1)));
                        if let Some(Some(n)) = lists.last_mut() {
                            text.push_str(&format!("{n}.  "));
                            *n += 1;
                        } else {
                            text.push_str("•  ");
                        }
                    }
                    _ => {}
                }
            }
            Event::End(tag) => {
                if let Some(Some(mut span)) = stack.pop() {
                    span.range.end = text.len();
                    if !span.range.is_empty() {
                        spans.push(span);
                    }
                }
                if let TagEnd::List(_) = tag {
                    lists.pop();
                }
                if matches!(
                    tag,
                    TagEnd::Paragraph
                        | TagEnd::Heading(_)
                        | TagEnd::Item
                        | TagEnd::CodeBlock
                        | TagEnd::BlockQuote(_)
                ) && !text.ends_with('\n')
                {
                    text.push('\n');
                }
            }
            Event::Text(t) | Event::Html(t) | Event::InlineHtml(t) => text.push_str(&t),
            Event::Code(t) => {
                let start = text.len();
                text.push_str(&t);
                spans.push(Span::new(CODE, start..text.len()));
            }
            Event::SoftBreak => text.push(' '),
            Event::HardBreak => text.push('\n'),
            Event::Rule => text.push_str("―  ―  ―\n"),
            Event::TaskListMarker(done) => {
                if text.ends_with("•  ") {
                    text.truncate(text.len() - "•  ".len());
                }
                text.push_str(if done { "☑  " } else { "☐  " });
            }
            _ => {}
        }
    }
    (text, spans)
}

// TextKit indexes UTF-16; CommonMark indexes UTF-8. Only character boundary
// entries are used. ASCII, the common case, needs no translation table.
fn utf16(s: &str, spans: &mut [Span]) {
    if s.is_ascii() {
        return;
    }
    let mut table = vec![0; s.len() + 1];
    let mut units = 0;
    for (pos, c) in s.char_indices() {
        table[pos] = units;
        units += c.len_utf16();
    }
    table[s.len()] = units;
    for span in spans {
        span.range = table[span.range.start]..table[span.range.end];
    }
}

type Sink = extern "C" fn(*mut std::ffi::c_void, u8, usize, usize, *const u8, usize);

/// Synchronously borrows the input and callback context; neither is retained.
///
/// # Safety
/// For a nonzero length, bytes must name a readable allocation of that length.
/// The callback must accept ctx and copy any payload it needs before returning.
#[no_mangle]
pub unsafe extern "C" fn mm_paint(
    bytes: *const u8,
    len: usize,
    reading: bool,
    ctx: *mut std::ffi::c_void,
    sink: Sink,
) {
    if bytes.is_null() || len == 0 {
        return;
    }
    if let Ok(s) = str::from_utf8(slice::from_raw_parts(bytes, len)) {
        let spans = if reading {
            let (text, mut spans) = read(s);
            sink(ctx, TEXT, 0, 0, text.as_ptr(), text.len());
            utf16(&text, &mut spans);
            spans
        } else {
            let mut spans = edit(s);
            utf16(s, &mut spans);
            spans
        };
        for span in spans {
            sink(
                ctx,
                span.kind,
                span.range.start,
                span.range.len(),
                span.value.as_ptr(),
                span.value.len(),
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn spans(s: &str) -> Vec<(u8, usize, usize)> {
        let mut spans = edit(s);
        utf16(s, &mut spans);
        spans
            .into_iter()
            .map(|s| (s.kind, s.range.start, s.range.len()))
            .collect()
    }
    #[test]
    fn utf16_not_bytes_or_scalar_indices() {
        assert_eq!(
            spans("🦀 **é**"),
            [(STRONG, 3, 5), (OPEN, 3, 2), (CLOSE, 6, 2)]
        );
    }
    #[test]
    fn literal_asterisks_are_not_emphasis() {
        assert!(spans(r"\*plain\*").is_empty());
        assert_eq!(
            spans("`**x**`"),
            [(CODE, 0, 7), (OPEN, 0, 1), (CLOSE, 6, 1)]
        );
        assert_eq!(spans("```\n**raw**\n```")[0].0, BLOCK);
    }
    #[test]
    fn nested_ranges_and_headings() {
        let p = spans("# **one _two_**\n");
        for kind in [H1, STRONG, EMPHASIS] {
            assert!(p.iter().any(|x| x.0 == kind));
        }
        assert!(p.contains(&(OPEN, 0, 2)));
        assert!(spans("~~gone~~").contains(&(STRIKE, 0, 8)));
    }

    #[test]
    fn links_keep_labels_and_resolve_references() {
        let input =
            "🦀 [**café**](https://a.test/(b)) [two][id] <me@example.com>\n\n[id]: https://b.test";
        let links: Vec<_> = edit(input).into_iter().filter(|s| s.kind == LINK).collect();
        assert_eq!(&input[links[0].range.clone()], "**café**");
        assert_eq!(links[0].value, "https://a.test/(b)");
        assert_eq!(links[1].value, "https://b.test");
        assert_eq!(links[2].value, "mailto:me@example.com");
        assert!(spans(input).contains(&(LINK, 4, 8)));
        let (text, mut spans) = read(input);
        assert_eq!(text, "🦀 café two me@example.com\n");
        utf16(&text, &mut spans);
        assert_eq!(spans.iter().find(|s| s.kind == LINK).unwrap().range, 3..7);
    }

    #[test]
    fn reader_preserves_structure_but_not_syntax() {
        let (text, spans) = read(
            "## Read\n\n> A\n> thought\n\n3. one\n4. two\n\n- [x] done\n\n```rs\n**raw**\n```",
        );
        assert_eq!(
            text,
            "Read\nA thought\n3.  one\n4.  two\n☑  done\n**raw**\n"
        );
        assert!(spans.iter().any(|s| s.kind == H1 + 1));
        assert!(spans.iter().any(|s| s.kind == QUOTE));
    }
}
