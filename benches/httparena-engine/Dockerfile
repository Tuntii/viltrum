FROM debian:bookworm-slim AS build

RUN apt-get -qq update && \
    apt-get -qy install --no-install-recommends ca-certificates curl unzip git gcc libc6-dev && \
    rm -rf /var/lib/apt/lists/*

# V 0.5.3 release (the version viltrum's CI pins) and viltrum at a release tag.
RUN curl -fsSL -o /tmp/v.zip https://github.com/vlang/v/releases/download/0.5.3/v_linux.zip && \
    unzip -q /tmp/v.zip -d /opt && rm /tmp/v.zip
ENV PATH=/opt/v:$PATH

# TlsOptions.own_stack needs v2.16.0 or later
ARG VILTRUM_REF=v2.20.7
RUN git clone --depth 1 --branch ${VILTRUM_REF} https://github.com/Tuntii/viltrum /root/.vmodules/viltrum

WORKDIR /app
COPY main.v pg.v grpc.v turn.v turn.h fortunes.html hot.txt ./
# The image is built on the host that runs it, so the compiler may use all of its CPU's
# instructions (BMI2 shifts, AVX2 copies), as other entries build with -march=native.
# hot.txt puts the functions every request runs next to each other: 17 pages of code a
# request against 29, which a worker that sleeps between requests finds cold. A name in it
# that no longer exists is ignored.
RUN v -cc gcc -prod -cflags "-march=native -ffunction-sections -fuse-ld=gold -Wl,--section-ordering-file=/app/hot.txt" -o server .

FROM debian:bookworm-slim
COPY --from=build /app/server /server
EXPOSE 8080 8081 8082 8443 8443/udp 9000
CMD ["/server"]
