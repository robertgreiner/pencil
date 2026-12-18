use pulldown_cmark::{Event, Options, Parser, Tag};
use std::{ops::Range, slice, str};

// These values are shared with native/Core.h.
const HEADING: u8 = 1;
const STRONG: u8 = 2;
const EMPHASIS: u8 = 3;
const STRIKE: u8 = 4;
const CODE: u8 = 5;
const MARK: u8 = 6;

fn parse(s: &str, mut emit: impl FnMut(u8, Range<usize>)) {
    let opt = Options::ENABLE_STRIKETHROUGH;
    for (event, range) in Parser::new_ext(s, opt).into_offset_iter() {
        let part = &s[range.clone()];
        let (kind, edge) = match event {
            Event::Start(Tag::Heading { .. }) => {
                emit(HEADING, range.clone());
                let n = part.bytes().take_while(|&b| b == b'#').count();
                if n > 0 {
                    emit(MARK, range.start..range.start + n);
                }
                continue;
            }
            Event::Start(Tag::Strong) => (STRONG, 2),
            Event::Start(Tag::Emphasis) => (EMPHASIS, 1),
            Event::Start(Tag::Strikethrough) => {
                (STRIKE, if part.starts_with("~~") { 2 } else { 1 })
            }
            Event::Code(_) => (CODE, part.bytes().take_while(|&b| b == b'`').count()),
            _ => continue,
        };
        emit(kind, range.clone());
        if edge > 0
            && part.len() >= 2 * edge
            && part.is_char_boundary(edge)
            && part.ends_with(&part[..edge])
        {
            emit(MARK, range.start..range.start + edge);
            emit(MARK, range.end - edge..range.end);
        }
    }
}

// TextKit indexes UTF-16; CommonMark indexes UTF-8. Only character boundary
// entries are used. ASCII, the common case, needs no translation table.
fn paint(s: &str, mut emit: impl FnMut(u8, usize, usize)) {
    if s.is_ascii() {
        return parse(s, |k, r| emit(k, r.start, r.len()));
    }
    let mut table = vec![0; s.len() + 1];
    let mut units = 0;
    for (pos, c) in s.char_indices() {
        table[pos] = units;
        units += c.len_utf16();
    }
    table[s.len()] = units;
    parse(s, |k, r| {
        emit(k, table[r.start], table[r.end] - table[r.start])
    });
}

type Sink = extern "C" fn(*mut std::ffi::c_void, u8, usize, usize);

/// Synchronously borrows the input and callback context; neither is retained.
///
/// # Safety
/// For a nonzero length, bytes must name a readable allocation of that length.
/// The callback must accept ctx for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn mm_paint(
    bytes: *const u8,
    len: usize,
    ctx: *mut std::ffi::c_void,
    sink: Sink,
) {
    if bytes.is_null() || len == 0 {
        return;
    }
    if let Ok(s) = str::from_utf8(slice::from_raw_parts(bytes, len)) {
        paint(s, |k, start, len| sink(ctx, k, start, len));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn spans(s: &str) -> Vec<(u8, usize, usize)> {
        let mut out = vec![];
        paint(s, |k, a, n| out.push((k, a, n)));
        out
    }
    #[test]
    fn utf16_not_bytes_or_scalar_indices() {
        assert_eq!(
            spans("🦀 **é**"),
            [(STRONG, 3, 5), (MARK, 3, 2), (MARK, 6, 2)]
        );
    }
    #[test]
    fn literal_asterisks_are_not_emphasis() {
        assert!(spans(r"\*plain\*").is_empty());
        assert_eq!(spans("`**x**`"), [(CODE, 0, 7), (MARK, 0, 1), (MARK, 6, 1)]);
        assert!(spans("```\n**raw**\n```").is_empty());
    }
    #[test]
    fn nested_ranges_and_headings() {
        let p = spans("# **one _two_**\n");
        for kind in [HEADING, STRONG, EMPHASIS] {
            assert!(p.iter().any(|x| x.0 == kind));
        }
        assert!(p.contains(&(MARK, 0, 1)));
        assert!(spans("~~gone~~").contains(&(STRIKE, 0, 8)));
    }
}
