using MediaBrowser.Common.Configuration;
using MediaBrowser.Common.Plugins;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Plugins;
using MediaBrowser.Model.Plugins;
using MediaBrowser.Model.Serialization;
using Microsoft.Extensions.DependencyInjection;

namespace Lgscobra.People;

/// <summary>
/// Lets the accounts of a server see each other's public profile in the
/// lgscobra.xyz app. It only reads: nothing of the library, the accounts or
/// their history is ever changed. What it writes is its own: a file of titles
/// that were opened and not watched (<see cref="Glances"/>), and a folder with
/// the scenes on people's pages (<see cref="SceneCutter"/>).
/// </summary>
public sealed class Plugin(IApplicationPaths paths, IXmlSerializer xml) : BasePlugin<BasePluginConfiguration>(paths, xml)
{
    public override string Name => "lgscobra.xyz People";

    public override Guid Id => new("5a0c6f0e-6f0b-4f5e-9d0a-7f3c1b1f6c21");

    public override string Description => "Public profiles and what everyone is watching, for the lgscobra.xyz app.";
}

public sealed class Services : IPluginServiceRegistrator
{
    public void RegisterServices(IServiceCollection serviceCollection, IServerApplicationHost applicationHost)
    {
        serviceCollection.AddSingleton<Presence>();
        serviceCollection.AddSingleton<Glances>();
        serviceCollection.AddHostedService(services => services.GetRequiredService<Glances>());
        serviceCollection.AddSingleton<DiaryCache>();
        serviceCollection.AddSingleton<SceneCutter>();
        serviceCollection.AddScoped<PeopleReader>();
    }
}
