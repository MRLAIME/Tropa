@echo off
:: Non-interactive helpers for utils\tropa-gui.ps1 (visual interface).
:: Keeps service.bat untouched (classic terminal menu).
setlocal EnableExtensions

if /i "%~1"=="install_strategy" goto :install_strategy_ext
if /i "%~1"=="remove_services" goto :remove_services_ext
if /i "%~1"=="ipset_update_ext" goto :ipset_update_ext
if /i "%~1"=="hosts_update_ext" goto :hosts_update_ext
if /i "%~1"=="load_user_lists" goto :load_user_lists_ext

exit /b 1


:: LOAD USER LISTS =====================
:load_user_lists
for %%I in ("%~dp0..") do set "LISTS_PATH=%%~fI\lists\"

if not exist "%LISTS_PATH%ipset-exclude-user.txt" (
    echo 203.0.113.113/32>"%LISTS_PATH%ipset-exclude-user.txt"
)
if not exist "%LISTS_PATH%list-general-user.txt" (
    echo # Never leave this file empty>"%LISTS_PATH%list-general-user.txt"
    echo domain.example.abc>>"%LISTS_PATH%list-general-user.txt"
)
if not exist "%LISTS_PATH%list-exclude-user.txt" (
    echo domain.example.abc>"%LISTS_PATH%list-exclude-user.txt"
)

exit /b


:load_user_lists_ext
call :load_user_lists
exit /b 0


:: TCP ENABLE ==========================
:tcp_enable
chcp 437 > nul
netsh interface tcp show global | findstr /i "timestamps" | findstr /i "enabled" > nul || netsh interface tcp set global timestamps=enabled > nul 2>&1
exit /b


:: GAME FILTER SETTINGS =================
:game_switch_status
chcp 437 > nul

set "gameFlagFile=%ROOT%\utils\game_filter.enabled"
set "GameFilterMode=disabled"
set "GameFilterTCPRange=1024-65535"
set "GameFilterUDPRange=1024-65535"
set "GameFilterStatus=disabled"
set "GameFilter=12"
set "GameFilterTCP=12"
set "GameFilterUDP=12"

if not exist "%gameFlagFile%" exit /b

set "GameFilterTCPCandidate="
set "GameFilterUDPCandidate="
for /f "usebackq tokens=1,* delims==" %%A in ("%gameFlagFile%") do (
    if /i "%%A"=="mode" set "GameFilterMode=%%B"
    if /i "%%A"=="all" set "GameFilterMode=all"
    if /i "%%A"=="udp" (
        if "%%B"=="" (set "GameFilterMode=udp") else set "GameFilterUDPCandidate=%%B"
    )
    if /i "%%A"=="tcp" (
        if "%%B"=="" (set "GameFilterMode=tcp") else set "GameFilterTCPCandidate=%%B"
    )
)

call :validate_game_filter_range "%GameFilterTCPCandidate%"
if defined ValidatedGameFilterRange set "GameFilterTCPRange=%ValidatedGameFilterRange%"
call :validate_game_filter_range "%GameFilterUDPCandidate%"
if defined ValidatedGameFilterRange set "GameFilterUDPRange=%ValidatedGameFilterRange%"

if /i "%GameFilterMode%"=="all" (
    set "GameFilterStatus=enabled (TCP and UDP)"
    set "GameFilter=%GameFilterTCPRange%"
    set "GameFilterTCP=%GameFilterTCPRange%"
    set "GameFilterUDP=%GameFilterUDPRange%"
) else if /i "%GameFilterMode%"=="tcp" (
    set "GameFilterStatus=enabled (TCP)"
    set "GameFilter=%GameFilterTCPRange%"
    set "GameFilterTCP=%GameFilterTCPRange%"
    set "GameFilterUDP=12"
) else if /i "%GameFilterMode%"=="udp" (
    set "GameFilterStatus=enabled (UDP)"
    set "GameFilter=%GameFilterUDPRange%"
    set "GameFilterTCP=12"
    set "GameFilterUDP=%GameFilterUDPRange%"
) else (
    set "GameFilterMode=disabled"
)
exit /b


:validate_game_filter_range
set "ValidatedGameFilterRange="
setlocal EnableDelayedExpansion
set "GameFilterRangeToValidate=%~1"
set "GameFilterRangeToValidate=!GameFilterRangeToValidate: =!"
if not defined GameFilterRangeToValidate exit /b
for %%A in ("!GameFilterRangeToValidate:,=" "!") do (
    call :gf_validate_item "%%~A"
    if not defined GameFilterRangeItemValid exit /b
)
endlocal & set "ValidatedGameFilterRange=%GameFilterRangeToValidate%"
exit /b


:gf_validate_item
set "GameFilterRangeItemValid="
setlocal EnableDelayedExpansion
set "GameFilterRangeItem=%~1"

echo(!GameFilterRangeItem!| findstr /r /x /c:"[1-9][0-9]*" /c:"[1-9][0-9]*-[1-9][0-9]*" > nul || exit /b
for /f "tokens=1,2 delims=-" %%A in ("!GameFilterRangeItem!") do (
    set "GameFilterRangeStart=%%A"
    set "GameFilterRangeEnd=%%B"
)
if not defined GameFilterRangeEnd set "GameFilterRangeEnd=!GameFilterRangeStart!"

if not "!GameFilterRangeStart:~5,1!"=="" exit /b
if not "!GameFilterRangeEnd:~5,1!"=="" exit /b
set /a GameFilterRangeStartNumber=GameFilterRangeStart, GameFilterRangeEndNumber=GameFilterRangeEnd
if !GameFilterRangeStartNumber! gtr 65535 exit /b
if !GameFilterRangeEndNumber! gtr 65535 exit /b
if !GameFilterRangeStartNumber! gtr !GameFilterRangeEndNumber! exit /b

endlocal & set "GameFilterRangeItemValid=1"
exit /b


:: REMOVE SERVICES =====================
:remove_services_ext
setlocal EnableDelayedExpansion
set "SRVCNAME=zapret"
sc query "!SRVCNAME!" >nul 2>&1
if !errorlevel!==0 (
    net stop "!SRVCNAME!" >nul 2>&1
    sc delete "!SRVCNAME!" >nul 2>&1
)
tasklist /FI "IMAGENAME eq winws.exe" | find /I "winws.exe" >nul
if !errorlevel!==0 taskkill /IM winws.exe /F >nul 2>&1
sc query "WinDivert" >nul 2>&1
if !errorlevel!==0 (
    net stop "WinDivert" >nul 2>&1
    sc delete "WinDivert" >nul 2>&1
)
net stop "WinDivert14" >nul 2>&1
sc delete "WinDivert14" >nul 2>&1
exit /b 0


:: IPSET UPDATE ========================
:ipset_update_ext
setlocal EnableDelayedExpansion
for %%I in ("%~dp0..") do set "ROOT=%%~fI"
set "listFile=%ROOT%\lists\ipset-all.txt"
set "tmpFile=%ROOT%\lists\ipset-all.txt.tmp"
set "url=https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt"

if not exist "%ROOT%\lists" mkdir "%ROOT%\lists" >nul 2>&1
if exist "!tmpFile!" del /f /q "!tmpFile!" >nul 2>&1

if exist "%SystemRoot%\System32\curl.exe" (
    curl --version | find "libcurl/7" >nul
    if !errorlevel!==0 (
        curl --ssl-no-revoke -L -f -s -o "!tmpFile!" "%url%"
    ) else (
        curl --ssl-revoke-best-effort -L -f -s -o "!tmpFile!" "%url%"
    )
) else (
    powershell -NoProfile -Command "$url = '%url%'; $out = '!tmpFile!'; try { $res = Invoke-WebRequest -Uri $url -TimeoutSec 15 -UseBasicParsing; if ($res.StatusCode -eq 200) { [IO.File]::WriteAllText($out, $res.Content); exit 0 } else { exit 1 } } catch { exit 1 }"
)

if errorlevel 1 (
    if exist "!tmpFile!" del /f /q "!tmpFile!" >nul 2>&1
    exit /b 1
)
if not exist "!tmpFile!" exit /b 1
for %%A in ("!tmpFile!") do if %%~zA LSS 64 (
    del /f /q "!tmpFile!" >nul 2>&1
    exit /b 1
)
move /y "!tmpFile!" "!listFile!" >nul
if errorlevel 1 exit /b 1
exit /b 0


:: HOSTS UPDATE =========================
:hosts_update_ext
setlocal EnableDelayedExpansion
set "hostsFile=%SystemRoot%\System32\drivers\etc\hosts"
set "hostsUrl=https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/hosts"
set "tempFile=%TEMP%\zapret_hosts.txt"
set "needsUpdate=0"
set "cacheBuster=%RANDOM%%RANDOM%%RANDOM%"
set "requestUrl=%hostsUrl%?t=%cacheBuster%"

if exist "%tempFile%" del /f /q "%tempFile%" >nul 2>&1

if exist "%SystemRoot%\System32\curl.exe" (
    curl -L -s -f -o "%tempFile%" "%requestUrl%"
) else (
    powershell -NoProfile -Command "$url = '%requestUrl%'; $out = '%tempFile%'; try { $res = Invoke-WebRequest -Uri $url -TimeoutSec 15 -UseBasicParsing; if ($res.StatusCode -eq 200) { [IO.File]::WriteAllText($out, $res.Content); exit 0 } else { exit 1 } } catch { exit 1 }"
)

if errorlevel 1 (
    if exist "%tempFile%" del /f /q "%tempFile%" >nul 2>&1
    exit /b 1
)
if not exist "%tempFile%" exit /b 1

set "firstLine="
set "lastLine="
for /f "usebackq delims=" %%a in ("%tempFile%") do (
    if not defined firstLine set "firstLine=%%a"
    set "lastLine=%%a"
)
if not defined firstLine (
    del /f /q "%tempFile%" >nul 2>&1
    exit /b 1
)

findstr /C:"!firstLine!" "%hostsFile%" >nul 2>&1
if !errorlevel! neq 0 set "needsUpdate=1"
findstr /C:"!lastLine!" "%hostsFile%" >nul 2>&1
if !errorlevel! neq 0 set "needsUpdate=1"

if "!needsUpdate!"=="1" (
    start "" notepad "%tempFile%"
    start "" explorer /select,"%hostsFile%"
    exit /b 2
)

if exist "%tempFile%" del /f /q "%tempFile%" >nul 2>&1
exit /b 0


:: INSTALL STRATEGY =====================
:install_strategy_ext
setlocal EnableDelayedExpansion
for %%I in ("%~dp0..") do set "ROOT=%%~fI"
set "STRATEGY=%~2"
set "BIN_PATH=%ROOT%\bin\"
set "INSTALL_RC=1"

if not defined STRATEGY (
    echo [ERROR] Strategy file is not specified
    exit /b 2
)
if not exist "%ROOT%\%STRATEGY%" (
    echo [ERROR] Strategy file not found: !STRATEGY!
    exit /b 2
)

call :load_user_lists
call :game_switch_status
call :tcp_enable
cd /d "%ROOT%"

:: Args that should be followed by value
set "args_with_value=sni host altorder"

:: Parsing args (mergeargs: 2=start param|3=arg with value|1=params args|0=default)
set "args="
set "capture=0"
set "mergeargs=0"
set "BIN=%ROOT%\bin\"
set "LISTS=%ROOT%\lists\"
set QUOTE="

for /f "tokens=*" %%a in ('type "!STRATEGY!"') do (
    set "line=%%a"
    call set "line=%%line:^!=EXCL_MARK%%"
    call set "line=!line!"

    echo !line! | findstr /i "winws.exe" >nul
    if not errorlevel 1 (
        set "capture=1"
    )

    if !capture!==1 (
        if not defined args (
            set "line=!line:*winws.exe"=!"
        )

        set "temp_args="
        for %%i in (!line!) do (
            set "arg=%%i"

            if not "!arg!"=="^" if not "!arg!"=="^^" (
                if "!arg:~0,2!" EQU "--" if not !mergeargs!==0 (
                    set "mergeargs=0"
                )

                if "!arg:~0,1!" EQU "!QUOTE!" (
                    set "arg=!arg:~1,-1!"

                    echo !arg! | findstr ":" >nul
                    if !errorlevel!==0 (
                        set "arg=\!QUOTE!!arg!\!QUOTE!"
                    ) else if "!arg:~0,1!"=="@" (
                        set "arg=\!QUOTE!@%ROOT%\!arg:~1!\!QUOTE!"
                    ) else (
                        set "arg=\!QUOTE!%ROOT%\!arg!\!QUOTE!"
                    )
                )

                if !mergeargs!==1 (
                    set "temp_args=!temp_args!,!arg!"
                ) else if !mergeargs!==3 (
                    set "temp_args=!temp_args!=!arg!"
                    set "mergeargs=1"
                ) else (
                    set "temp_args=!temp_args! !arg!"
                )

                if "!arg:~0,2!" EQU "--" (
                    set "mergeargs=2"
                ) else if !mergeargs! GEQ 1 (
                    if !mergeargs!==2 set "mergeargs=1"

                    for %%x in (!args_with_value!) do (
                        if /i "%%x"=="!arg!" (
                            set "mergeargs=3"
                        )
                    )
                )
            )
        )

        if not "!temp_args!"=="" (
            set "args=!args! !temp_args!"
        )
    )
)

:: Creating service with parsed args
set ARGS=%args%
call set "ARGS=%%ARGS:EXCL_MARK=^!%%"
echo Final args: !ARGS!
set SRVCNAME=zapret

net stop %SRVCNAME% >nul 2>&1
sc delete %SRVCNAME% >nul 2>&1
sc create %SRVCNAME% binPath= "\"%BIN_PATH%winws.exe\" !ARGS!" DisplayName= "zapret" start= auto
sc description %SRVCNAME% "Zapret DPI bypass software"
sc start %SRVCNAME%
set "INSTALL_RC=!errorlevel!"
for %%F in ("!STRATEGY!") do (
    set "filename=%%~nF"
)
reg add "HKLM\System\CurrentControlSet\Services\zapret" /v zapret-discord-youtube /t REG_SZ /d "!filename!" /f >nul
exit /b !INSTALL_RC!
