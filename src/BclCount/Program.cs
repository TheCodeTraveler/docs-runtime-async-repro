using System.Reflection;
using System.Reflection.Metadata;
using System.Reflection.PortableExecutable;

string directory = args[0];
int totalAsync = 0, totalStateMachine = 0, totalIterator = 0, assembliesWithStateMachines = 0;
Console.WriteLine($"Directory: {directory}");
Console.WriteLine("Assembly | runtime-async methods | [AsyncStateMachine] | [AsyncIteratorStateMachine]");
foreach (string path in Directory.GetFiles(directory, "*.dll").OrderBy(p => p, StringComparer.Ordinal))
{
    using FileStream stream = File.OpenRead(path);
    using PEReader peReader = new(stream);
    if (!peReader.HasMetadata)
    {
        continue;
    }

    MetadataReader reader = peReader.GetMetadataReader();
    int asyncCount = 0, stateMachineCount = 0, iteratorCount = 0;
    foreach (MethodDefinitionHandle handle in reader.MethodDefinitions)
    {
        MethodDefinition method = reader.GetMethodDefinition(handle);
        if (((int)method.ImplAttributes & 0x2000) != 0)
        {
            asyncCount++;
        }

        foreach (CustomAttributeHandle attributeHandle in method.GetCustomAttributes())
        {
            string attributeName = GetAttributeTypeName(reader, reader.GetCustomAttribute(attributeHandle));
            if (attributeName == "AsyncStateMachineAttribute")
            {
                stateMachineCount++;
            }
            else if (attributeName == "AsyncIteratorStateMachineAttribute")
            {
                iteratorCount++;
            }
        }
    }

    totalAsync += asyncCount;
    totalStateMachine += stateMachineCount;
    totalIterator += iteratorCount;
    if (stateMachineCount + iteratorCount > 0)
    {
        assembliesWithStateMachines++;
    }

    if (asyncCount + stateMachineCount + iteratorCount > 0)
    {
        Console.WriteLine($"{Path.GetFileName(path)} | {asyncCount} | {stateMachineCount} | {iteratorCount}");
    }
}

Console.WriteLine($"TOTAL | {totalAsync} | {totalStateMachine} | {totalIterator}");
Console.WriteLine($"Assemblies that still contain compiler-generated async state machines: {assembliesWithStateMachines}");

static string GetAttributeTypeName(MetadataReader reader, CustomAttribute attribute)
{
    EntityHandle typeHandle = attribute.Constructor.Kind switch
    {
        HandleKind.MemberReference => reader.GetMemberReference((MemberReferenceHandle)attribute.Constructor).Parent,
        HandleKind.MethodDefinition => reader.GetMethodDefinition((MethodDefinitionHandle)attribute.Constructor).GetDeclaringType(),
        _ => default,
    };

    return typeHandle.Kind switch
    {
        HandleKind.TypeReference => reader.GetString(reader.GetTypeReference((TypeReferenceHandle)typeHandle).Name),
        HandleKind.TypeDefinition => reader.GetString(reader.GetTypeDefinition((TypeDefinitionHandle)typeHandle).Name),
        _ => string.Empty,
    };
}
