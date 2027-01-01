//! 把输入文本切分为“句 × 字”的分析副本，不改写原文。

/// 判断是否为 CJK 统一表意文字（覆盖常用区、扩展 A、兼容区与扩展 B 起步区）。
pub fn is_cjk(ch: char) -> bool {
    matches!(
        ch as u32,
        0x3400..=0x4DBF | 0x4E00..=0x9FFF | 0xF900..=0xFAFF | 0x20000..=0x2A6DF
    )
}

/// 以标点、空白与非 CJK 字符为界切分诗句；连续分隔符不产生空句。
pub fn split_lines(text: &str) -> Vec<String> {
    let mut lines = Vec::new();
    let mut current = String::new();
    for ch in text.chars() {
        if is_cjk(ch) {
            current.push(ch);
        } else if !current.is_empty() {
            lines.push(std::mem::take(&mut current));
        }
    }
    if !current.is_empty() {
        lines.push(current);
    }
    lines
}

/// 把诗句拆成字符数组。
pub fn line_chars(line: &str) -> Vec<char> {
    line.chars().filter(|c| is_cjk(*c)).collect()
}
