@echo off
chcp 65001 >nul
title LTX · 推送到 GitHub
setlocal
set "HERE=%~dp0"
cd /d "%HERE%"

set "GIT=C:\Program Files\Git\cmd\git.exe"
if not exist "%GIT%" set "GIT=git"

echo.
echo 当前远端：
"%GIT%" remote -v
echo.
echo 即将推送 main 分支到：
"%GIT%" remote get-url origin
echo.
echo 如果弹窗要求登录：选 "Sign in with your browser"，用 GitHub 账号授权即可。
echo 私有仓库也可以直接用 Personal Access Token 当密码。
echo.
pause

"%GIT%" push -u origin main
set "CODE=%ERRORLEVEL%"
echo.
if not "%CODE%"=="0" (
  echo 推送失败。常见原因：
  echo   1. 仓库还没建 —— 先去 GitHub 新建一个空仓库（名字要和上面地址一致，不要勾 README）
  echo   2. 名字不对 —— 改地址： git remote set-url origin https://github.com/hahajia/你的仓库名.git
  echo   3. 没有权限 —— 登录时用有 repo 权限的账号或 token
) else (
  echo 推送成功。打开 https://github.com/hahajia  进入仓库的 Actions 页面即可看到编译。
)
echo.
pause