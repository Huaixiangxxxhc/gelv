use metre_core::DataPack;

pub fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
}

/// 把“入”归入仄类，“中”视为未定，其余原样返回。
pub fn normalize_tone(tone: &str) -> &str {
    match tone {
        "入" => "仄",
        "中" => "?",
        other => other,
    }
}

/// 取某字的第一条读音：(拼音, 平仄, 韵部)。
pub fn first_reading(data: &DataPack, ch: char) -> Option<(String, String, Option<String>)> {
    let key = ch.to_string();
    data.readings(&key).first().map(|r| {
        (
            r.pinyin.clone(),
            normalize_tone(&r.tone).to_string(),
            r.rhyme.clone(),
        )
    })
}

pub fn first_tone(data: &DataPack, ch: char) -> Option<String> {
    first_reading(data, ch).map(|(_, tone, _)| tone)
}

pub fn opposite_tone(tone: &str) -> &'static str {
    match tone {
        "平" => "仄",
        "仄" => "平",
        _ => "?",
    }
}
