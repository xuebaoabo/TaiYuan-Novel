# Windows 本地 Qwen 小说工作流 - 快速启动

> 目标：让本地 Qwen 真正负责小说正文生成，ChatGPT 只负责策划、审稿和返修要求。

---

## 1. 安装 Ollama

Windows PowerShell：

```powershell
irm https://ollama.com/install.ps1 | iex
```

安装完成后检查：

```powershell
ollama --version
```

---

## 2. 下载 Qwen

当前工作流默认使用：

```powershell
ollama pull qwen3:8b
```

首次可先用 8B 跑通流程。

如果机器内存/显存比较充足，后续可测试：

```powershell
ollama pull qwen3:14b
```

用于比较 8B 与 14B 在小说文风、服从任务卡、人物一致性和返修质量上的差异。

---

## 3. 确保本地有小说仓库

如果已经 clone 过，只需要进入仓库并更新：

```powershell
cd <你的 TaiYuan-Novel 本地目录>
git pull
```

如果本地还没有：

```powershell
git clone https://github.com/xuebaoabo/TaiYuan-Novel.git
cd TaiYuan-Novel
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
5. 调用本机 `qwen3:8b`；
6. 关闭思维链输出，只保存小说正文；
7. 将结果写入：

```text
qwen_output/V01/C001_S1.md
```

---

## 5. 后续场景如何运行

第1章场景2：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 -Chapter C001 -Scene 2 -ContextFile .\qwen_output\V01\C001_S1.md
```

第1章场景3：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 -Chapter C001 -Scene 3 -ContextFile .\qwen_output\V01\C001_S2.md
```

`-ContextFile` 只提供上一段已经验收的正文末尾用于衔接，脚本最多读取最后约5000字符，避免上下文无限膨胀。

---

## 6. 更换模型

例如改用 Qwen3 14B：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 -Chapter C001 -Scene 1 -Model qwen3:14b
```

这样可以直接进行同一任务的模型 A/B 对比。

推荐试水时保留不同模型输出，例如手工重命名为：

```text
C001_S1_qwen3-8b.md
C001_S1_qwen3-14b.md
```

然后让 ChatGPT 对比：

- Canon 遵守情况；
- 人物一致性；
- 文风；
- 重复信息；
- 跑偏程度；
- 哪个版本更适合作为小说正文基线。

---

## 7. Qwen 输出之后怎么办

Qwen 生成后，正式流程不是让 ChatGPT 重写。

流程应为：

```text
Qwen 初稿
   ↓
ChatGPT 审稿
   ↓
通过 / 小修 / 重写
   ↓
如果需修改：ChatGPT 给返修清单
   ↓
Qwen 按返修清单重新生成
   ↓
ChatGPT 再验收
   ↓
通过稿进入正式正文
```

为了让 ChatGPT 可以直接通过 GitHub 阅读 Qwen 输出，可以将生成文件提交到仓库：

```powershell
git add qwen_output/V01/C001_S1.md
git commit -m "draft: qwen C001 scene 1"
git push
```

然后在 ChatGPT 中直接说：

```text
审稿第1章场景1的 Qwen 输出。
```

ChatGPT 将读取仓库文件进行审稿，而不是代写正文。

---

## 8. 当前正式起点

当前第一次真实实验任务：

```text
第1卷
第1章《界外醒来》
场景1《意识归来》
```

运行命令：

```powershell
powershell -ExecutionPolicy Bypass -File .\workflow\Run-QwenScene.ps1 -Chapter C001 -Scene 1
```

这一步生成的结果，才是本项目第一份真正的本地 Qwen 正文实验稿。
