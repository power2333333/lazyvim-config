@echo off
setlocal
set "NVIM_APPNAME=nvim"
set "XDG_CONFIG_HOME=%~dp0config"
set "XDG_DATA_HOME=%~dp0data"
set "XDG_STATE_HOME=%~dp0state"
set "XDG_CACHE_HOME=%~dp0cache"
nvim.exe -u "%XDG_CONFIG_HOME%\nvim\init.lua" %*
exit /b %ERRORLEVEL%
