Set s = CreateObject("WScript.Shell")
d = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
s.Run "powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & d & "\avisos-github.ps1""", 0, False
