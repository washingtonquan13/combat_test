@echo off
rem Builds hair_springs.dll. GODOT_CPP: a godot-cpp 4.4 folder with its release library built.
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
if "%GODOT_CPP%"=="" (echo set GODOT_CPP first & exit /b 1)
set G=%GODOT_CPP%
cd /d "%~dp0"
if not exist obj mkdir obj
cl /nologo /LD /O2 /MT /std:c++17 /utf-8 /DNOMINMAX /DWIN32_LEAN_AND_MEAN /D_HAS_EXCEPTIONS=0 /DTYPED_METHOD_BIND /DWINDOWS_ENABLED /DWIN32 /D_WIN32 /DNDEBUG /I "%G%\include" /I "%G%\gen\include" /I "%G%\gdextension" hair_springs.cpp /Fo:obj\ /link /OUT:..\bin\hair_springs.dll /IMPLIB:obj\hair_springs.lib "%G%\bin\libgodot-cpp.windows.template_release.x86_64.lib"
