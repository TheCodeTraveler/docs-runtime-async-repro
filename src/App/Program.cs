using System.Reflection;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;

static class Program
{
    static async Task<int> PlainAsync()
    {
        await Task.Yield();
        return 1;
    }

    [AsyncMethodBuilder(typeof(PoolingAsyncValueTaskMethodBuilder<>))]
    static async ValueTask<int> PooledAsync()
    {
        await Task.Yield();
        return 2;
    }

    static string Describe(string name)
    {
        MethodInfo method = typeof(Program).GetMethod(name, BindingFlags.NonPublic | BindingFlags.Static)!;
        bool isRuntimeAsync = (method.MethodImplementationFlags & (MethodImplAttributes)0x2000) != 0;
        bool hasStateMachine = method.GetCustomAttribute<AsyncStateMachineAttribute>() is not null;
        return $"{name}: implFlags={method.MethodImplementationFlags} runtimeAsync={isRuntimeAsync} [AsyncStateMachine]={hasStateMachine}";
    }

    static async Task Main()
    {
        Console.WriteLine($"Runtime: {System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription}");
        Console.WriteLine(Describe(nameof(PlainAsync)));
        Console.WriteLine(Describe(nameof(PooledAsync)));
        Task<int> pending = PlainAsync();
        Console.WriteLine($"PlainAsync() pending task type: {pending.GetType().FullName}");
        Console.WriteLine($"Results: {await pending} {await PooledAsync()}");
    }
}
