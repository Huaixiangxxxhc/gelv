//! 命令行示例：读取数据包与诗句，输出验证报告 JSON。
//!
//! ```text
//! cargo run --example validate -- --datapack tests/fixtures/poetry_fixture.json --text "白日依山尽，黄河入海流。欲穷千里目，更上一层楼。"
//! cargo run --example validate -- --datapack tests/fixtures/poetry_fixture.json --file poem.txt --profile loose
//! ```

use metre_core::{validate, DataPack, ValidateRequest};
use std::env;
use std::fs;
use std::process;

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let mut datapack = String::from("tests/fixtures/poetry_fixture.json");
    let mut text: Option<String> = None;
    let mut file: Option<String> = None;
    let mut profile: Option<String> = None;
    let mut genre: Option<String> = None;
    let mut compact = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--datapack" => {
                i += 1;
                datapack = args
                    .get(i)
                    .cloned()
                    .unwrap_or_else(|| usage("缺少 --datapack 参数"));
            }
            "--text" => {
                i += 1;
                text = Some(
                    args.get(i)
                        .cloned()
                        .unwrap_or_else(|| usage("缺少 --text 参数")),
                );
            }
            "--file" => {
                i += 1;
                file = Some(
                    args.get(i)
                        .cloned()
                        .unwrap_or_else(|| usage("缺少 --file 参数")),
                );
            }
            "--profile" => {
                i += 1;
                profile = Some(
                    args.get(i)
                        .cloned()
                        .unwrap_or_else(|| usage("缺少 --profile 参数")),
                );
            }
            "--genre" => {
                i += 1;
                genre = Some(
                    args.get(i)
                        .cloned()
                        .unwrap_or_else(|| usage("缺少 --genre 参数")),
                );
            }
            "--compact" => compact = true,
            other => usage(&format!("未知参数：{}", other)),
        }
        i += 1;
    }

    let text = match (text, file) {
        (Some(t), _) => t,
        (None, Some(path)) => fs::read_to_string(&path).unwrap_or_else(|e| {
            eprintln!("无法读取 {}：{}", path, e);
            process::exit(2);
        }),
        (None, None) => usage("需要 --text 或 --file"),
    };

    let raw = fs::read_to_string(&datapack).unwrap_or_else(|e| {
        eprintln!("无法读取数据包 {}：{}", datapack, e);
        process::exit(2);
    });
    let pack = DataPack::from_json_str(&raw).unwrap_or_else(|e| {
        eprintln!("数据包解析失败：{}", e);
        process::exit(2);
    });

    let mut req = ValidateRequest::new(text);
    req.profile = profile;
    req.genre = genre;
    let report = validate(&req, &pack);
    let json = if compact {
        serde_json::to_string(&report).expect("report serializes")
    } else {
        serde_json::to_string_pretty(&report).expect("report serializes")
    };
    println!("{}", json);
}

fn usage(message: &str) -> ! {
    eprintln!("{}", message);
    eprintln!(
        "用法：cargo run --example validate -- --datapack <pack.json> (--text <诗句> | --file <路径>) [--profile strict|loose] [--genre shi|auto] [--compact]"
    );
    process::exit(2);
}
