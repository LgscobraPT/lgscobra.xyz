"""slowline.py <listen> <to> <file>: passes connections on; the file says how many KB/s all of them get together (0 = nothing, -1 = all)."""
import asyncio, sys, time
listen, to, file = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
have = 0.0
last = time.monotonic()


def rate():
    try:
        return float(open(file).read().strip() or -1)
    except Exception:
        return -1


async def take(n):
    global have, last
    while True:
        r = rate()
        if r < 0:
            return
        now = time.monotonic()
        have = min(have + (now - last) * r * 1024, max(r * 1024 * 0.25, 1))
        last = now
        if r > 0 and have > 0:
            have -= n
            return
        await asyncio.sleep(0.02)


async def pump(reader, writer, slow):
    try:
        while data := await reader.read(16384):
            if slow:
                await take(len(data))
            writer.write(data)
            await writer.drain()
    except Exception:
        pass
    finally:
        try:
            writer.close()
        except Exception:
            pass


async def one(reader, writer):
    try:
        r2, w2 = await asyncio.open_connection('127.0.0.1', to)
    except Exception:
        writer.close()
        return
    await asyncio.gather(pump(reader, w2, False), pump(r2, writer, True))


async def main():
    server = await asyncio.start_server(one, '127.0.0.1', listen, limit=65536)
    async with server:
        await server.serve_forever()

asyncio.run(main())
