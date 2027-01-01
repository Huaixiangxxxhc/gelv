/* metre-ffi C ABI 头文件（CX-005，ABI 版本 1）
 *
 * 用法示例：
 *
 *   MetrePack *pack = metre_pack_create(datapack_json);
 *   if (!pack) { fprintf(stderr, "%s\n", metre_ffi_last_error()); return 1; }
 *   char *resp = metre_validate(pack, "{\"text\":\"白日依山尽，黄河入海流。\"}");
 *   printf("%s\n", resp);
 *   metre_string_free(resp);
 *   metre_pack_destroy(pack);
 */
#ifndef METRE_FFI_H
#define METRE_FFI_H

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

typedef struct MetrePack MetrePack;

/* 返回当前 ABI 版本（1）。 */
uint32_t metre_ffi_abi_version(void);

/* 返回当前线程最近一次错误信息（空字符串表示无错误）；不需释放。 */
const char *metre_ffi_last_error(void);

/* 由数据包 JSON 创建句柄；失败返回 NULL，错误见 metre_ffi_last_error。 */
MetrePack *metre_pack_create(const char *datapack_json);

/* 释放句柄。 */
void metre_pack_destroy(MetrePack *pack);

/* 校验：返回 JSON 信封（ffi-response.schema.json），调用方必须用 metre_string_free 释放。 */
/* 请求 JSON 示例：{"text":"...","genre":"auto","profile":"strict","include_explain":true} */
/* genre 支持 auto/shi/ci；ci 或 auto 命中词谱时需数据包含可选 spectrum 字段。 */
char *metre_validate(const MetrePack *pack, const char *request_json);

/* 释放本库返回的字符串。 */
void metre_string_free(char *ptr);

#ifdef __cplusplus
}
#endif

#endif /* METRE_FFI_H */
