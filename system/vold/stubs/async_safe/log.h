#pragma once
#include <log/log.h>
#define async_safe_format_log(prio, tag, fmt, ...) __android_log_print(prio, tag, fmt, ##__VA_ARGS__)
