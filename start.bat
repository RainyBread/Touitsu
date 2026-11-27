@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"
set PYTHONUTF8=1

if exist ".venv\Scripts\python.exe" goto have_venv
echo [Touitsu] 创建虚拟环境...
where py >nul 2>nul
if %errorlevel%==0 (
  py -3.11 -m venv .venv
) else (
  python -m venv .venv
)
if not exist ".venv\Scripts\python.exe" (
  echo [Touitsu] 未找到可用的 Python 3.11+。请先安装 Python 并重新运行。
  pause
  exit /b 1
)

:have_venv
if not exist ".venv\.installed" (
  echo [Touitsu] 安装基础依赖（不包含可选的 fugashi/UniDic）...
  ".venv\Scripts\python.exe" -m pip install -e .
  if errorlevel 1 (
    echo [Touitsu] 依赖安装失败。请检查网络/Python 后重试。
    pause
    exit /b 1
  )
  echo installed> ".venv\.installed"
  echo [Touitsu] 提示：读音/音调是可选增强；安装 fugashi 并在设置中选择 UniDic 后可用。
)

echo [Touitsu] 启动服务...
".venv\Scripts\python.exe" -m touitsu serve --open
if errorlevel 1 pause
endlocal
