# 安装与首次使用指南

> 适用对象：Windows 普通用户（Web 端）与本地部署用户  
> 预计耗时：首次配置约 10–20 分钟；完成配置后日常启动约 30 秒

本指南带你完成 Touitsu 的安装、启动、导入第一批词典以及配置可选的 UniDic 读音/音调增强。

---

## 1. 环境准备

- **Python 3.11 或更高版本**（Windows 安装时请务必勾选 **Add Python to PATH**）。
- **自备词典文件（`.mdx` / `.mdd` / `.css`）**：Touitsu 本身不内置任何词典或 UniDic 数据，请自备并遵守各自许可。
  - 如果你暂时还没有现成的 `.mdx` 词典，可以先用内置 CLI 从几条测试数据快速生成一本体验词典，详见 [制作词典（build-pipeline.md）](../build-pipeline.md)。

---

## 2. 启动 Touitsu

### 方式一：Windows 一键启动（推荐）

双击仓库根目录的 **`start.bat`**。

脚本会自动完成以下工作：
1. 创建虚拟环境 `.venv` 并安装基础依赖（不编译 `fugashi`、不下载 UniDic）；
2. 启动本地服务并自动打开浏览器访问 `http://127.0.0.1:8765`。

### 方式二：命令行手动启动

```powershell
# 创建并激活虚拟环境（Windows PowerShell）
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1

# 安装基础依赖（可编辑模式）
pip install -e .

# 启动服务并自动打开浏览器
python -m touitsu serve --open
```

也可以直接使用 CLI 入口 `touitsu serve --open`，或通过 uvicorn 启动：

```powershell
uvicorn touitsu.api.asgi:app --host 127.0.0.1 --port 8765
```

> **注意**：请勿使用 `python -O` 启动（`mdict-utils` 的完整性校验依赖 `assert`）。

---

## 3. 导入第一批词典

首次打开 `http://127.0.0.1:8765` 时，界面会弹出**首次使用向导**；你也可以随时点击顶部 **「词典库」→「添加词典」** 进入：

1. 点击 **「选择文件夹…」**，选择存放 `.mdx` 的目录（支持包含子文件夹）。
2. 点击 **「扫描」**：服务端以**只读方式**扫描目录，预览列表会显示词典名称、自动推断的标签、分组（默认取词典源根目录名）以及冲突状态。
3. 勾选需要导入的词典，点击 **「导入所选」**。
   - **关于「加入词典源」**：默认不勾选。勾选后会将**整个根目录**（包括本次未勾选的词典）注册为词典源，下次启动时自动扫描发现新词典。
4. 导入后系统会在后台建立键索引；首次查询未建索引的词典时也会自动补建。

> **源文件只读保证**：Touitsu 永远不会修改或删除你的 `.mdx` / `.mdd` / `.css` 源文件；所有索引、配置与派生数据均保存在仓库内的 `data/` 目录。

---

## 4. 配置 UniDic 读音与音调（推荐增强，可选）

缺少 UniDic 时，基础查词、活用还原与多词典并置均可正常使用；安装 UniDic 后将解锁**假名读音索引**、**音调条**以及**划词读音胶囊与词带**。

1. 在仓库根目录激活虚拟环境并安装 `fugashi`：
   ```powershell
   .\.venv\Scripts\Activate.ps1
   pip install -e .[readings]
   # 或直接执行：pip install fugashi
   ```
2. 从 [NINJAL 官方 UniDic 页面](https://clrd.ninjal.ac.jp/unidic/) 下载编译版 UniDic（解压后目录内需包含 `sys.dic` 与 `dicrc`）。
3. 在浏览器中点击右上角 **⚙ 设置 → UniDic →「选择 UniDic 文件夹…」**，选中解压后的 UniDic 目录。
4. 点击 **「构建全部读音」**，等待后台任务完成即可。

> `fugashi` 本身就是 MeCab 的 Python 绑定，查询热路径不会启动外部 `mecab` 命令行。如需兼容/诊断后端，可额外安装 `pip install -e .[mecab]`。

---

## 5. 下一步

- 熟悉查词模式、多词典并置、划词音调与今日词单：[查词与阅读指南](search-and-reading.md)
- 管理词典标签、排序、诊断修复与局域网访问：[词典库、修复与数据管理](library-and-repair.md)
- 导出 Anki 卡片与导入语料词频：[Anki 导出](../anki-export.md) ｜ [语料词频](../frequency.md)
- 遇到启动或显示问题：[故障排查（FAQ）](faq.md)
