using System;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;

static class Program
{
    static void Sink(__arglist) { }

#if OPT_OUT
    [RuntimeAsyncMethodGeneration(false)]
#endif
    static async Task UsesArglist()
    {
        await Task.Yield();
        Sink(__arglist(1, 2));
    }

    static async Task Main() => await UsesArglist();
}

#if OPT_OUT
namespace System.Runtime.CompilerServices
{
    // The compiler looks the attribute up by name; the BCL does not ship it publicly, so user code declares it.
    [AttributeUsage(AttributeTargets.Method)]
    sealed class RuntimeAsyncMethodGenerationAttribute(bool enabled) : Attribute
    {
        public bool Enabled { get; } = enabled;
    }
}
#endif
