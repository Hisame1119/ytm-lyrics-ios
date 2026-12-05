Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
repoDir = fso.GetParentFolderName(scriptDir)
serverScript = fso.BuildPath(scriptDir, "serve_web.mjs")
nodeExe = "C:\Program Files\nodejs\node.exe"
If Not fso.FileExists(nodeExe) Then
  nodeExe = "node"
End If
shell.CurrentDirectory = repoDir
exitCode = shell.Run("""" & nodeExe & """ """ & serverScript & """", 0, True)
WScript.Quit exitCode
