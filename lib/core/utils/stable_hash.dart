/// 跨进程稳定的 FNV-1a 64 位哈希（十六进制），用于缓存键命名
library;

import 'dart:convert';

String stableHashHex(String input) {
  var hash = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final byte in utf8.encode(input)) {
    hash ^= byte;
    hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
