# Windows 本地 Qwen 小说工作流 - 快速启动

> 目标：让本地 Qwen 真正负责小说正文生成，ChatGPT 只负责策划、审稿、返修要求和流程优化。

---

## 1. 当前实际模型

本项目当前使用的本地模型是：

**Qwen3-30B-A3B-Instruct-2507 Q4_K_M**

运行环境：

- Ollama
- 本地 GGUF / Q4_K_M 量化
- 当前工作流上下文上限：65536

注意：`Qwen3-30B-A3B-Instruct-2507` 是官方明确的 **non-thinking / Instruct** 版本，本身不会输出 `<think>` 思维链，因此不需要额外开启或关闭 thinking 模式。

---

## 2. 先确认 Ollama 和模型已经存在

PowerShell：

```powershell
ollama --version
ollama list
```

不需要重新下载 8B 或 14B。

只要 `ollama list` 中已经能看到你的 `Qwen3-30B-A3B-Instruct-2507 Q4_K_M` 即可。

脚本会尝试自动匹配名称中同时包含：

- qwen3
- 30b
- a3b
- instruct
- 2507

的本地模型。

如果你的 Ollama 模型使用了自定义名称，自动匹配失败时，直接通过 `-Model` 传入 `ollama list` 中显示的完整名称。

例如：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 `
  -Chapter C001 `
  -Scene 1 `
  -Model "你的实际Ollama模型名"
```

---

## 3. 获取最新小说仓库

```powershell
cd <你的 TaiYuan-Novel 本地目录>
git pull
```

---

## 4. 第一次正式运行

在仓库根目录执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 -Chapter C001 -Scene 1
```

脚本会自动：

1. 读取 `canon/PROJECT_CANON.md`；
2. 读取 `canon/CHARACTERS.md`；
3. 读取 `tasks/V01/C001.md`；
4. 只提取场景1；
5. 自动寻找本机 Qwen3-30B-A3B-Instruct-2507；
6. 使用 65536 上下文上限；
7. 调用本机 Ollama；
8. 将小说正文写入：

```text
qwen_output/V01/C001_S1.md
```

同时保存一次实验元数据：

```text
qwen_output/V01/C001_S1.meta.json
```

元数据包括：

- 实际模型名；
- 参数规模；
- 量化级别；
- context；
- temperature / top_p / top_k；
- repeat_penalty；
- 输入/输出 token 统计（若 Ollama 返回）；
- 本次生成耗时。

这样以后可以真正比较不同参数和不同量化版本，而不是只凭感觉判断。

---

## 5. 当前基线采样参数

第一轮实验先尽量贴近 Qwen 官方对 2507 Instruct 的建议：

```text
temperature    = 0.7
top_p          = 0.8
top_k          = 20
min_p          = 0
repeat_penalty = 1.05
num_ctx        = 65536
num_predict    = 2200
```

其中 `repeat_penalty=1.05` 是我们针对小说重复表达做的轻度控制，不宜一开始设得太高。

先固定一组基线跑 3—5 个场景，再根据实际输出调整，避免一开始同时改很多参数，失去实验可比性。

---

## 6. 后续场景如何运行

第1章场景2：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 `
  -Chapter C001 `
  -Scene 2 `
  -ContextFile .\qwen_output\V01\C001_S1.md
```

第1章场景3：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 `
  -Chapter C001 `
  -Scene 3 `
  -ContextFile .\qwen_output\V01\C001_S2.md
```

`-ContextFile` 只截取上一场景末尾约5000字符用于衔接，不把全部历史正文无限累积进 prompt。

---

## 7. 这个模型用于小说时重点观察什么

### 7.1 重复表达

2507 官方自己就特别提示，可以通过 repetition / presence penalty 一类参数缓解无休止重复。

小说中重点观察：

- 同一种句式是否反复出现；
- “他沉默片刻”“眼神微动”“心中一动”等动作模板是否重复；
- 同一设定是否隔几段又解释一次；
- 结尾是否频繁使用总结式句型。

### 7.2 长文本中的细节一致性

模型官方长上下文能力很强，但“能找到信息”不等于“几十章小说一直保持细节一致”。

因此工作流仍然采用：

- Canon 负责长期事实；
- 章节卡负责当前剧情；
- 上一场景短上下文负责语言衔接；
- ChatGPT 负责一致性审查。

不要因为有 65K context 就把整本小说全部塞进每次生成。

### 7.3 MoE 模型的深度上限

模型总参数约 30B，但每个 token 实际只激活约 3B 级参数。

优势是本地运行效率高；风险是复杂长篇人物心理、非常细腻的因果和多层隐喻不应期待它自动像大型稠密模型一样一次处理得很好。

这也是为什么本项目使用“小场景 + 强约束 + 审稿返修”，而不是一次让它自由写整章甚至整卷。

### 7.4 Q4_K_M 量化

Q4_K_M 是质量和内存占用之间比较合理的平衡点，但仍是 4bit 量化，不等同于 BF16 原模型。

第一阶段先用它建立基线。如果以后发现：

- 文字细节明显单一；
- 人物微妙差异不足；
- 复杂约束容易丢失；

可以在相同任务、相同采样参数下 A/B 测一次 Q5_K_M，再决定是否值得增加内存占用。

---

## 8. Qwen 输出之后怎么办

正式流程：

```text
Qwen 初稿
   ↓
ChatGPT 审稿（不代写正文）
   ↓
通过 / 小修 / 重写
   ↓
若需修改：ChatGPT 给返修清单
   ↓
Qwen 按返修清单返修
   ↓
ChatGPT 再验收
   ↓
通过稿进入正式正文
```

生成后可提交到 GitHub：

```powershell
git add qwen_output/V01/C001_S1.md qwen_output/V01/C001_S1.meta.json
git commit -m "draft: qwen C001 scene 1"
git push
```

然后在 ChatGPT 里说：

```text
审稿第1章场景1的 Qwen 输出。
```

---

## 9. 当前正式起点

```text
第1卷
第1章《界外醒来》
场景1《意识归来》
```

运行：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 -Chapter C001 -Scene 1
```

这一步产出的内容才是本项目第一份正式的本地 Qwen 小说实验稿。
