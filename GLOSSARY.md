# 超慢跑节拍器

为超慢跑（低强度慢跑，步频约 160–200 步/分）提供稳定节拍提示的 App。iPhone 与 Apple Watch 协同，以 Apple Watch 为主。

## Language

**超慢跑 (Super Slow Jog)**：
一种低强度慢跑方式，以较高步频（约 160–200 步/分）、小步幅前进。
_Avoid_: 慢跑、低心率跑

**BPM (Beats Per Minute)**：
每分钟节拍数，即节拍器的速度，数值上等于用户的目标**步频**。
_Avoid_: 速度、节奏

**步频 (Cadence)**：
每分钟迈步数。节拍器的 **BPM** 即目标步频，用户每拍迈一步。
_Avoid_: 步速、配速

**节拍 (Tick)**：
节拍器发出的一次声音提示，对应一步。
_Avoid_: 滴答声、beep、提示音

**节拍会话 (Metronome Session)**：
从「开始」到「结束」的一次节拍播放周期。状态机：待机(idle) → 播放(playing) ⇄ 暂停(paused) → 结束(回到 idle)。
_Avoid_: 训练、跑步、session

**音频播放模块 (Audio Playback Module)**：
把 **BPM** 转成连续声音**节拍**的播放层。Apple Watch 端为声音节拍实现；iPhone 端 MVP 只预留接口、不实现。
_Avoid_: 播放器、音频引擎

**同步 (Sync)**：
iPhone 与 Apple Watch 之间保持 **BPM** 一致的过程。
_Avoid_: 传输、推送

**音频路由 (Audio Route)**：
声音**节拍**的输出通道——蓝牙耳机或手表内置扬声器。系统按可用性自动选择（有蓝牙走蓝牙，否则走内置扬声器；不支持扬声器播放媒体的机型只能走蓝牙）。
_Avoid_: 输出、声道
