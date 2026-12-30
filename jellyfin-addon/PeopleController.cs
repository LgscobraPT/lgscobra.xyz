using System.Net.Mime;
using Jellyfin.Database.Implementations.Entities;
using MediaBrowser.Controller.Net;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Lgscobra.People;

[ApiController]
[Authorize]
[Route("Lgscobra")]
[Produces(MediaTypeNames.Application.Json)]
public sealed class PeopleController(PeopleReader reader, Presence presence, IAuthorizationContext authorization)
    : ControllerBase
{
    private static readonly string Version = typeof(Plugin).Assembly.GetName().Version!.ToString(3);

    /// <summary>Everyone on the server and what they are doing.</summary>
    /// <param name="profile">The profile that asks, one of the account's own.</param>
    [HttpGet("People")]
    public async Task<ActionResult<PeopleAnswer>> GetPeople([FromQuery] string? profile)
    {
        if (await Caller().ConfigureAwait(false) is not var (user, device))
        {
            return Forbid();
        }

        var speaker = reader.Speaker(user, profile);
        if (device is not null)
        {
            presence.Open(user.Id, device, speaker.Profile);
        }

        return new PeopleAnswer(Version, reader.List(speaker));
    }

    [HttpGet("People/{id}")]
    public async Task<ActionResult<ProfileAnswer>> GetProfile([FromRoute] string id, [FromQuery] string? profile)
    {
        if (await Caller().ConfigureAwait(false) is not var (user, _))
        {
            return Forbid();
        }

        return PersonKey.Parse(id) is { } key && reader.Read(key, reader.Speaker(user, profile)) is { } answer
            ? answer
            : NotFound();
    }

    /// <summary>
    /// A person's own photo. Open like the server's own account pictures: the
    /// app loads pictures by their address alone.
    /// </summary>
    [HttpGet("People/{id}/Photo")]
    [AllowAnonymous]
    [Produces("image/png")]
    [ResponseCache(Duration = 60 * 60 * 24 * 30)]
    public ActionResult GetPhoto([FromRoute] string id) =>
        PersonKey.Parse(id) is { } key && reader.Photo(key) is { } photo ? File(photo, "image/png") : NotFound();

    /// <summary>Says which profile this device is on, and what it plays.</summary>
    [HttpPost("Here")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<ActionResult> PostHere([FromBody] HereNote here)
    {
        if (await Caller().ConfigureAwait(false) is not var (user, device) || device is null)
        {
            return Forbid();
        }

        var profile = reader.Speaker(user, here.Profile).Profile;
        presence.Put(user.Id, device, here, profile);
        reader.Tell(user, device, here, profile);
        return NoContent();
    }

    /// <summary>Null for a key of the server's own, which is no one.</summary>
    private async Task<(User User, string? Device)?> Caller()
    {
        var info = await authorization.GetAuthorizationInfo(HttpContext).ConfigureAwait(false);
        return info.User is { } user ? (user, info.DeviceId) : null;
    }
}
