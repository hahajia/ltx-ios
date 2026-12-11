@echo off
chcp 65001 >nul
title LTX 局域网数据服务
setlocal
set "HERE=%~dp0"
cd /d "%HERE%"

set "NODE="
where node >nul 2>nul
if not errorlevel 1 for /f "delims=" %%i in ('where node') do if not defined NODE set "NODE=%%i"
if not defined NODE if exist "%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\node\bin\node.exe" set "NODE=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\node\bin\node.exe"
if not defined NODE if exist "%ProgramFiles%\nodejs\node.exe" set "NODE=%ProgramFiles%\nodejs\node.exe"
if not defined NODE if exist "%ProgramFiles(x86)%\nodejs\node.exe" set "NODE=%ProgramFiles(x86)%\nodejs\node.exe"
if not defined NODE if exist "%LOCALAPPDATA%\Programs\nodejs\node.exe" set "NODE=%LOCALAPPDATA%\Programs\nodejs\node.exe"
if not defined NODE goto nonode

echo.
echo 正在启动局域网服务，窗口别关…
"%NODE%" "%HERE%pc-server\serve.mjs" %*
set "CODE=%ERRORLEVEL%"
echo.
if not "%CODE%"=="0" (
  echo [启动失败] 退出码 %CODE%
  echo 常见原因：文件被占用 / 端口全被占 / Node 版本过低。
  echo 可以把上面的报错截图发我。
) else (
  echo 服务已停止。
)
echo.
pause
exit /b

:nonode
echo [错误] 没找到 Node.js，本服务需要它。
echo 安装地址：https://nodejs.org/zh-cn  ^(LTS 版^)
pause
exit /b 1