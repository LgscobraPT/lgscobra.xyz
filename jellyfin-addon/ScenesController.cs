using System.Net.Mime;
using Jellyfin.Database.Implementations.Entities;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Net;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Lgscobra.People;

/// <summary>Scenes for the banners on people's pages, of films the one who asks may see.</summary>
[ApiController]
[Authorize]
[Route("Lgscobra/Scenes/{itemId}/{piece}")]
public sealed class ScenesController(SceneCutter scenes, ILibraryManager library, IAuthorizationContext authorization) : ControllerBase
{
    /// <summary>Shorter than what stands between the app and the server may wait.</summary>
    private static readonly TimeSpan Patience = TimeSpan.FromSeconds(10);

    /// <summary>Whether a piece is there; has it made where it is not.</summary>
    [HttpGet]
    [Produces(MediaTypeNames.Application.Json)]
    public async Task<ActionResult<SceneAnswer>> GetState([FromRoute] Guid itemId, [FromRoute] string piece) =>
        await Wanted(itemId, piece).ConfigureAwait(false) is var (video, wanted)
            ? new SceneAnswer((await scenes.Ask(video, wanted, Patience).ConfigureAwait(false)).ToString())
            : NotFound();

    [HttpGet("Picture")]
    [Produces("image/webp")]
    [ResponseCache(Duration = 60 * 60 * 24 * 30, Location = ResponseCacheLocation.Client)]
    public async Task<ActionResult> GetPicture([FromRoute] Guid itemId, [FromRoute] string piece) =>
        await Wanted(itemId, piece).ConfigureAwait(false) is var (video, wanted) && scenes.Find(video, wanted) is { } file
            ? PhysicalFile(file, "image/webp", true)
            : NotFound();

    private async Task<(Video Video, ScenePiece Piece)?> Wanted(Guid itemId, string piece)
    {
        var info = await authorization.GetAuthorizationInfo(HttpContext).ConfigureAwait(false);
        return info.User is { } user && ScenePiece.Parse(piece) is { } wanted && library.GetItemById<Video>(itemId, user) is { } video
            ? (video, wanted)
            : null;
    }
}
