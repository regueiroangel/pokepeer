//! Edicion quirurgica de `mkxp.json`.
//!
//! El archivo de mkxp-z es JSON con comentarios y cada juego trae el suyo, asi
//! que no se puede leer y volver a escribir: se localiza `preloadScript` con un
//! analizador de simbolos y solo se toca lo imprescindible.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Kind {
    Punct(u8),
    Str,
    Word,
}

#[derive(Clone, Copy, Debug)]
struct Token {
    kind: Kind,
    start: usize,
    end: usize,
}

#[derive(Debug, PartialEq, Eq)]
pub enum MkxpError {
    /// El archivo no tiene la forma esperada; el texto dice que fallo.
    Malformed(&'static str),
}

impl std::fmt::Display for MkxpError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let MkxpError::Malformed(why) = self;
        f.write_str(why)
    }
}

const KEY: &str = "preloadScript";

fn tokenize(text: &str) -> Result<Vec<Token>, MkxpError> {
    let b = text.as_bytes();
    let mut out = Vec::new();
    let mut i = if text.starts_with('\u{feff}') { 3 } else { 0 };
    while i < b.len() {
        let c = b[i];
        match c {
            _ if c.is_ascii_whitespace() => i += 1,
            b'/' if b.get(i + 1) == Some(&b'/') => {
                while i < b.len() && b[i] != b'\n' {
                    i += 1;
                }
            }
            b'/' if b.get(i + 1) == Some(&b'*') => {
                let close = text[i + 2..].find("*/").ok_or(MkxpError::Malformed("comentario sin cerrar"))?;
                i += 2 + close + 2;
            }
            b'{' | b'}' | b'[' | b']' | b':' | b',' => {
                out.push(Token { kind: Kind::Punct(c), start: i, end: i + 1 });
                i += 1;
            }
            b'"' | b'\'' => {
                let start = i;
                i += 1;
                loop {
                    match b.get(i) {
                        None | Some(b'\n') => return Err(MkxpError::Malformed("texto sin cerrar")),
                        Some(b'\\') => i += 2,
                        Some(&q) if q == c => break,
                        Some(_) => i += 1,
                    }
                }
                i += 1;
                out.push(Token { kind: Kind::Str, start, end: i });
            }
            _ => {
                let start = i;
                while i < b.len()
                    && !b[i].is_ascii_whitespace()
                    && !b"{}[]:,\"'".contains(&b[i])
                    && !(b[i] == b'/' && matches!(b.get(i + 1), Some(b'/' | b'*')))
                {
                    i += 1;
                }
                if i == start {
                    return Err(MkxpError::Malformed("caracter inesperado"));
                }
                out.push(Token { kind: Kind::Word, start, end: i });
            }
        }
    }
    let mut stack = Vec::new();
    for t in &out {
        match t.kind {
            Kind::Punct(b'{') => stack.push(b'}'),
            Kind::Punct(b'[') => stack.push(b']'),
            Kind::Punct(c @ (b'}' | b']')) if stack.pop() != Some(c) => {
                return Err(MkxpError::Malformed("llaves o corchetes descuadrados"));
            }
            _ => {}
        }
    }
    if !stack.is_empty() {
        return Err(MkxpError::Malformed("llaves o corchetes sin cerrar"));
    }
    match (out.first(), out.last()) {
        (Some(a), Some(z)) if a.kind == Kind::Punct(b'{') && z.kind == Kind::Punct(b'}') => Ok(out),
        _ => Err(MkxpError::Malformed("no es un objeto JSON")),
    }
}

fn value_of<'a>(text: &'a str, t: &Token) -> &'a str {
    let raw = &text[t.start..t.end];
    if t.kind == Kind::Str { &raw[1..raw.len() - 1] } else { raw }
}

/// Indices de los simbolos de la clave `preloadScript` del objeto raiz:
/// (clave, primer simbolo del valor, ultimo simbolo del valor).
fn find_key(text: &str, tokens: &[Token]) -> Result<Option<(usize, usize, usize)>, MkxpError> {
    let mut depth = 0i32;
    let mut found = None;
    for (i, t) in tokens.iter().enumerate() {
        match t.kind {
            Kind::Punct(b'{' | b'[') => depth += 1,
            Kind::Punct(b'}' | b']') => depth -= 1,
            Kind::Str | Kind::Word
                if depth == 1
                    && value_of(text, t) == KEY
                    && tokens.get(i + 1).map(|n| n.kind) == Some(Kind::Punct(b':')) =>
            {
                let first = i + 2;
                let value = tokens.get(first).ok_or(MkxpError::Malformed("preloadScript sin valor"))?;
                let last = match value.kind {
                    Kind::Punct(b'[') => closing(tokens, first),
                    Kind::Str => first,
                    _ => return Err(MkxpError::Malformed("preloadScript no es una lista")),
                };
                // mkxp-z se queda con la ultima aparicion de una clave repetida.
                found = Some((i, first, last));
            }
            _ => {}
        }
    }
    Ok(found)
}

fn closing(tokens: &[Token], open: usize) -> usize {
    let mut depth = 0i32;
    for (i, t) in tokens.iter().enumerate().skip(open) {
        match t.kind {
            Kind::Punct(b'{' | b'[') => depth += 1,
            Kind::Punct(b'}' | b']') => {
                depth -= 1;
                if depth == 0 {
                    return i;
                }
            }
            _ => {}
        }
    }
    tokens.len() - 1
}

/// Rutas que `mkxp.json` carga antes del juego.
pub fn preload_entries(text: &str) -> Result<Vec<String>, MkxpError> {
    let tokens = tokenize(text)?;
    Ok(match find_key(text, &tokens)? {
        None => Vec::new(),
        Some((_, first, last)) => tokens[first..=last]
            .iter()
            .filter(|t| t.kind == Kind::Str)
            .map(|t| value_of(text, t).replace("\\/", "/").replace("\\\\", "\\"))
            .collect(),
    })
}

fn line_start(text: &str, pos: usize) -> usize {
    text[..pos].rfind('\n').map_or(0, |i| i + 1)
}

fn indent_of(text: &str, pos: usize) -> &str {
    let start = line_start(text, pos);
    let line = &text[start..pos];
    let end = line.find(|c: char| c != ' ' && c != '\t').unwrap_or(line.len());
    &line[..end]
}

/// Anade `entry` al final de `preloadScript`. `None` si ya estaba.
pub fn add_preload(text: &str, entry: &str) -> Result<Option<String>, MkxpError> {
    if preload_entries(text)?.iter().any(|e| e == entry) {
        return Ok(None);
    }
    let tokens = tokenize(text)?;
    let newline = if text.contains("\r\n") { "\r\n" } else { "\n" };
    let quoted = format!("\"{entry}\"");
    let mut out = text.to_string();
    match find_key(text, &tokens)? {
        Some((_, first, last)) if tokens[first].kind == Kind::Punct(b'[') => {
            let open = tokens[first];
            if last == first + 1 {
                out.insert_str(open.end, &quoted);
            } else {
                let prev = tokens[last - 1];
                let multiline = text[open.end..tokens[last].start].contains('\n');
                // Si la lista ya acaba en coma, la entrada nueva lleva la suya:
                // asi quitarla deja el archivo como estaba.
                let trailing = prev.kind == Kind::Punct(b',');
                let (comma, tail) = if trailing { ("", ",") } else { (",", "") };
                let quoted = format!("{quoted}{tail}");
                if multiline {
                    // La linea nueva va justo antes del corchete de cierre, para
                    // no llevarse un comentario al final de la anterior.
                    let indent = indent_of(text, tokens[first + 1].start).to_string();
                    let close = tokens[last];
                    let at = line_start(text, close.start);
                    if text[at..close.start].trim().is_empty() {
                        out.insert_str(at, &format!("{indent}{quoted}{newline}"));
                    } else {
                        out.insert_str(close.start, &format!("{newline}{indent}{quoted}"));
                    }
                    out.insert_str(prev.end, comma);
                } else {
                    let space = if trailing { "" } else { " " };
                    out.insert_str(prev.end, &format!("{comma}{space}{quoted}"));
                }
            }
        }
        Some((_, first, _)) => {
            // Un unico texto: se convierte en lista.
            let value = tokens[first];
            let old = &text[value.start..value.end];
            out.replace_range(value.start..value.end, &format!("[{old}, {quoted}]"));
        }
        None => {
            let close = tokens[tokens.len() - 1];
            let prev = tokens[tokens.len() - 2];
            let comma = if matches!(prev.kind, Kind::Punct(b'{' | b',')) { "" } else { "," };
            // El mkxp.json de Pokemon Z acaba en coma: se respeta su estilo.
            let tail = if prev.kind == Kind::Punct(b',') { "," } else { "" };
            let line = format!("  \"{KEY}\": [{quoted}]{tail}");
            let at = line_start(text, close.start);
            if at >= prev.end && text[at..close.start].trim().is_empty() {
                out.insert_str(at, &format!("{line}{newline}"));
            } else {
                out.insert_str(close.start, &format!("{newline}{line}{newline}"));
            }
            out.insert_str(prev.end, comma);
        }
    }
    if !preload_entries(&out)?.iter().any(|e| e == entry) {
        return Err(MkxpError::Malformed("no se pudo anadir la entrada"));
    }
    Ok(Some(out))
}

/// Quita `entry` de `preloadScript`; si la lista queda vacia, quita la clave.
/// `None` si no estaba.
pub fn remove_preload(text: &str, entry: &str) -> Result<Option<String>, MkxpError> {
    if !preload_entries(text)?.iter().any(|e| e == entry) {
        return Ok(None);
    }
    let mut out = text.to_string();
    loop {
        let tokens = tokenize(&out)?;
        let Some((key, first, last)) = find_key(&out, &tokens)? else { break };
        let hit = (first..=last)
            .find(|&i| tokens[i].kind == Kind::Str && value_of(&out, &tokens[i]).replace("\\/", "/") == entry);
        let Some(hit) = hit else { break };
        let only = tokens[first..=last].iter().filter(|t| t.kind == Kind::Str).count() == 1;
        if only {
            remove_span(&mut out, &tokens, key, last);
        } else {
            remove_span(&mut out, &tokens, hit, hit);
        }
    }
    tokenize(&out)?;
    Ok(Some(out))
}

/// Borra los simbolos `from..=to` junto con una coma vecina y, si la linea queda
/// en blanco, la linea entera.
fn remove_span(text: &mut String, tokens: &[Token], from: usize, to: usize) {
    let comma = |t: Option<&Token>| t.filter(|t| t.kind == Kind::Punct(b',')).copied();
    let after = comma(tokens.get(to + 1));
    let before = comma(from.checked_sub(1).and_then(|i| tokens.get(i)));
    let (mut start, mut end) = (tokens[from].start, tokens[to].end);
    let mut orphan = None;
    if let Some(after) = after {
        end = after.end;
        while matches!(text.as_bytes().get(end), Some(b' ' | b'\t')) {
            end += 1;
        }
    } else if let Some(before) = before {
        if text[before.end..start].contains('\n') {
            orphan = Some(before);
        } else {
            start = before.start;
        }
    }
    // Linea completa si fuera de lo borrado solo queda espacio.
    let head = line_start(text, start);
    let tail = text[end..].find('\n').map_or(text.len(), |i| end + i + 1);
    if text[head..start].trim().is_empty() && text[end..tail].trim().is_empty() {
        start = head;
        end = tail;
    }
    text.replace_range(start..end, "");
    if let Some(c) = orphan {
        text.replace_range(c.start..c.end, "");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const P: &str = "P2P/p2p_preload.rb";
    const B: &str = "P2P/pokepeer_desktop.rb";

    // El mkxp.json real de Pokemon Z antes de instalar nada.
    const Z: &str = "{\n    \"vsync\": false,\n     \"windowTitle\": \"Pokemon Z\",\n    \"syncToRefreshrate\": false,\n     \"subImageFix\": false,\n     \"enableBlitting\": true\n}\n";

    #[test]
    fn creates_the_key_and_removing_it_restores_the_file() {
        let added = add_preload(Z, P).unwrap().unwrap();
        assert_eq!(preload_entries(&added).unwrap(), [P]);
        let two = add_preload(&added, B).unwrap().unwrap();
        assert_eq!(preload_entries(&two).unwrap(), [P, B]);
        let one = remove_preload(&two, B).unwrap().unwrap();
        assert_eq!(one, added);
        let none = remove_preload(&one, P).unwrap().unwrap();
        assert_eq!(preload_entries(&none).unwrap(), Vec::<String>::new());
        assert!(!none.contains("preloadScript"), "{none}");
        assert!(none.contains("\"enableBlitting\": true"), "{none}");
    }

    #[test]
    fn adding_twice_changes_nothing() {
        let added = add_preload(Z, P).unwrap().unwrap();
        assert_eq!(add_preload(&added, P).unwrap(), None);
        assert_eq!(remove_preload(Z, P).unwrap(), None);
    }

    #[test]
    fn commented_out_keys_and_trailing_comments_are_left_alone() {
        let text = "{\n  // \"preloadScript\": [\"viejo.rb\"],\n  \"vsync\": true // sin coma\n}\n";
        let out = add_preload(text, P).unwrap().unwrap();
        assert!(out.contains("// \"preloadScript\": [\"viejo.rb\"],"), "{out}");
        assert!(out.contains("\"vsync\": true, // sin coma"), "{out}");
        assert_eq!(preload_entries(&out).unwrap(), [P]);
    }

    #[test]
    fn appends_to_a_multiline_list_keeping_other_entries() {
        let text = "{\r\n  \"preloadScript\": [\r\n    \"otro.rb\" // del juego\r\n  ],\r\n  \"vsync\": true\r\n}\r\n";
        let out = add_preload(text, P).unwrap().unwrap();
        assert_eq!(preload_entries(&out).unwrap(), ["otro.rb", P]);
        assert!(out.contains("\"otro.rb\", // del juego\r\n    \"P2P/p2p_preload.rb\"\r\n"), "{out:?}");
        let back = remove_preload(&out, P).unwrap().unwrap();
        assert_eq!(back, text);
    }

    #[test]
    fn handles_trailing_commas_empty_lists_and_a_single_string() {
        for text in
            ["{\"preloadScript\": []}", "{\"preloadScript\": [\"a.rb\",]}", "{\"preloadScript\": \"a.rb\"}", "{}"]
        {
            let out = add_preload(text, P).unwrap().unwrap();
            assert!(preload_entries(&out).unwrap().iter().any(|e| e == P), "{text} -> {out}");
            let back = remove_preload(&out, P).unwrap().unwrap();
            assert!(!preload_entries(&back).unwrap().iter().any(|e| e == P), "{back}");
        }
    }

    #[test]
    fn a_nested_key_with_the_same_name_is_not_the_one() {
        let text = "{\"x\": {\"preloadScript\": [\"n.rb\"]}, \"y\": 1}";
        assert!(preload_entries(text).unwrap().is_empty());
        let out = add_preload(text, P).unwrap().unwrap();
        assert_eq!(preload_entries(&out).unwrap(), [P]);
        assert!(out.contains("\"n.rb\""));
    }

    #[test]
    fn two_entries_round_trip_byte_for_byte() {
        // La forma del archivo real de Pokemon Z: coma tras la ultima clave,
        // comentarios hasta la llave y finales CRLF.
        let real = "{\r\n    // \"preloadScript\": [\"my_win32_wrapper.rb\",\r\n    //                   \"ruby18_fixes.rb\"],\r\n     \"enableBlitting\": true,\r\n\r\n    // \"execName\": \"Game\"\r\n}\r\n";
        let multiline = "{\n  \"preloadScript\": [\n    \"a.rb\",\n  ],\n  \"x\": 1\n}\n";
        let plain = "{\n  \"x\": 1\n}\n";
        let inline = "{\"preloadScript\": [\"a.rb\",]}";
        for text in [real, multiline, plain, inline, Z] {
            let one = add_preload(text, P).unwrap().unwrap();
            let two = add_preload(&one, B).unwrap().unwrap();
            assert_eq!(preload_entries(&two).unwrap().last().map(String::as_str), Some(B));
            let back = remove_preload(&two, B).unwrap().unwrap();
            let back = remove_preload(&back, P).unwrap().unwrap();
            assert_eq!(back, text);
        }
    }

    #[test]
    fn broken_files_are_refused() {
        for text in ["", "{", "[1]", "{\"a\": \"sin cerrar}", "{\"preloadScript\": 3}"] {
            assert!(add_preload(text, P).is_err(), "{text:?}");
        }
    }
}
