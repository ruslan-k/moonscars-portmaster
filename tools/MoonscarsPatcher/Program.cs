using Mono.Cecil;
using Mono.Cecil.Cil;

static int MainPatch(string src, string dst)
{
    var resolver = new DefaultAssemblyResolver();
    resolver.AddSearchDirectory(Path.GetDirectoryName(Path.GetFullPath(src))!);
    using var asm = AssemblyDefinition.ReadAssembly(src, new ReaderParameters { AssemblyResolver = resolver });
    var mod = asm.MainModule;

    // Stub AchievementsControllerBase.get_Instance() -> return null (prevents GOG Galaxy P/Invoke crash)
    var achBase = mod.GetType("AchievementsControllerBase") ?? throw new Exception("AchievementsControllerBase not found");
    var getInst = achBase.Methods.First(m => m.Name == "get_Instance");
    getInst.Body.Instructions.Clear();
    getInst.Body.ExceptionHandlers.Clear();
    getInst.Body.Variables.Clear();
    var il = getInst.Body.GetILProcessor();
    il.Emit(OpCodes.Ldnull);
    il.Emit(OpCodes.Ret);
    Console.WriteLine("  [MoonscarsPatcher] Stubbed AchievementsControllerBase.get_Instance() -> null");

    asm.Write(dst);
    return 0;
}

static int FirstpassPatch(string src, string dst)
{
    var resolver = new DefaultAssemblyResolver();
    resolver.AddSearchDirectory(Path.GetDirectoryName(Path.GetFullPath(src))!);
    using var asm = AssemblyDefinition.ReadAssembly(src, new ReaderParameters { AssemblyResolver = resolver });
    var mod = asm.MainModule;

    var gog = mod.GetType("GogGalaxyManager");
    if (gog != null)
    {
        foreach (var mName in new[] { "Awake", "Update", "OnDestroy" })
        {
            var m = gog.Methods.FirstOrDefault(x => x.Name == mName && x.HasBody);
            if (m != null)
            {
                m.Body.Instructions.Clear();
                m.Body.ExceptionHandlers.Clear();
                m.Body.Variables.Clear();
                m.Body.GetILProcessor().Emit(OpCodes.Ret);
                Console.WriteLine($"  [MoonscarsPatcher] Stubbed GogGalaxyManager.{mName}()");
            }
        }
        var signedIn = gog.Methods.FirstOrDefault(x => x.Name == "get_IsSignedIn" && x.HasBody);
        if (signedIn != null)
        {
            signedIn.Body.Instructions.Clear();
            signedIn.Body.ExceptionHandlers.Clear();
            signedIn.Body.Variables.Clear();
            var il = signedIn.Body.GetILProcessor();
            il.Emit(OpCodes.Ldc_I4_0);
            il.Emit(OpCodes.Ret);
            Console.WriteLine("  [MoonscarsPatcher] Stubbed GogGalaxyManager.get_IsSignedIn() -> false");
        }
    }

    asm.Write(dst);
    return 0;
}

static int InputSystemPatch(string src, string dst)
{
    var resolver = new DefaultAssemblyResolver();
    resolver.AddSearchDirectory(Path.GetDirectoryName(Path.GetFullPath(src))!);
    using var asm = AssemblyDefinition.ReadAssembly(src, new ReaderParameters { AssemblyResolver = resolver });
    var mod = asm.MainModule;

    // Make asmpatch's AndroidGamepadForPlayer layout extend XInputController (which inherits from Gamepad)
    // so handhelds with any USB VID/PID match Moonscars' <XInputController> bindings in
    // PlayerActionsAsset, UIActionsAsset, and KeysUI (both C# and serialized .assets).
    var inputSystem = mod.GetType("UnityEngine.InputSystem.InputSystem")
        ?? throw new Exception("UnityEngine.InputSystem.InputSystem not found");
    var init = inputSystem.Methods.First(m => m.Name == "PerformDefaultPluginInitialization" && m.HasBody);
    int patched = 0;
    const string from = "\"name\":\"AndroidGamepadForPlayer\",\"extend\":\"Gamepad\"";
    const string to   = "\"name\":\"AndroidGamepadForPlayer\",\"extend\":\"XInputController\"";
    foreach (var ins in init.Body.Instructions)
    {
        if (ins.OpCode == OpCodes.Ldstr && ins.Operand is string s && s.Contains(from))
        {
            ins.Operand = s.Replace(from, to);
            patched++;
        }
    }
    if (patched == 0)
        throw new Exception("AndroidGamepadForPlayer layout string not found in Unity.InputSystem.dll (run asmpatch --with=inputsystem-android first)");
    Console.WriteLine($"  [MoonscarsPatcher] Upgraded AndroidGamepadForPlayer -> extend XInputController ({patched}x)");

    asm.Write(dst);
    return 0;
}

if (args.Length != 3 || (args[0] != "--main" && args[0] != "--firstpass" && args[0] != "--inputsystem"))
{
    Console.Error.WriteLine("Usage: MoonscarsPatcher <--main|--firstpass|--inputsystem> <input.dll> <output.dll>");
    return 2;
}

return args[0] switch
{
    "--main" => MainPatch(args[1], args[2]),
    "--firstpass" => FirstpassPatch(args[1], args[2]),
    "--inputsystem" => InputSystemPatch(args[1], args[2]),
    _ => 2
};
