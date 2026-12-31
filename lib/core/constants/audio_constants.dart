/// 音频常量定义（对应需求文档 2.6 / 2.7 节）
library;

/// 1.0 支持导入的格式白名单（F-02）
const List<String> kSupportedInputExtensions = ['mp3', 'aac', 'wav', 'm4a'];

/// 导出格式后缀
const String kMp3Extension = 'mp3';
const String kM4aExtension = 'm4a';

/// 拼接处防爆音淡入淡出默认时长（F-09，推荐 20ms~30ms）
const int kDefaultFadeDurationMs = 20;

/// 首尾保护淡入淡出（F-09，推荐 15ms）
const int kEdgeFadeDurationMs = 15;

/// 主轨道片段音量与淡入淡出可调范围（F-07 片段编辑面板 / F-09）
const double kMinClipVolume = 0.0;
const double kMaxClipVolume = 2.0;
const double kDefaultClipVolume = 1.0;
const int kMaxClipFadeMs = 5000;

/// 非破坏性裁剪的最小有效区间（F-04，>= 0.5 秒）
const int kMinClipDurationMs = 500;

/// 拼接队列片段数量约束（F-07：支持 2~20 段顺序拼接；单段可由 F-10 直接导出）
const int kMinSpliceClips = 2;
const int kMaxSpliceClips = 20;

/// 导入音频允许的时长区间（文档 2.5 节 ffprobe 校验规则，防极端内存/磁盘风险）
const int kMinImportDurationMs = 500;
const int kMaxImportDurationMs = 7200 * 1000; // 2 小时

/// 波形目标柱子数（文档 2.5 节流式抽稀，1200~2000 根）
const int kWaveformBarCount = 1600;

/// 波形抽稀临时 PCM 采样率（1000Hz 单声道 16-bit，文档 2.5 节）
const int kWaveformPcmSampleRate = 1000;

/// 长音频波形分段解码：时长超过阈值时按窗口分段解码，减少单次解码耗时与内存峰值
const int kWaveformChunkThresholdMs = 10 * 60 * 1000; // 10 分钟
const int kWaveformChunkWindowMs = 5 * 60 * 1000; // 每段 5 分钟

/// 波形多级缩略的粗粒度柱子数（缓存高分辨率峰值，可按任意 barCount 降采样）
const int kWaveformCoarseBarCount = 200;

/// 片段变速范围（B3：0.5x ~ 2.0x，不变调）
const double kMinClipSpeed = 0.5;
const double kMaxClipSpeed = 2.0;
const double kDefaultClipSpeed = 1.0;

/// 片段变调范围（B3：-12 ~ +12 半音）
const int kMinPitchSemitones = -12;
const int kMaxPitchSemitones = 12;
const int kDefaultPitchSemitones = 0;

/// 统一归一化采样率与声道（F-08）
const int kNormalizedSampleRate = 44100;
const int kNormalizedChannels = 2;

/// 试听滑块拖动防抖（文档 2.7 节避坑规范 2）
const int kPreviewSeekDebounceMs = 80;

/// 临时工作目录缓存过期时长（文档 2.7 节避坑规范 5）
const int kCacheExpireHours = 24;

/// 导出前磁盘空间预留系数（码率 × 时长 × 2.5 倍余量，文档 2.7 节）
const double kExportDiskSafetyFactor = 2.5;
