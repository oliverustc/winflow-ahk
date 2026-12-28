#Requires AutoHotkey v2.0

; 只预热连接了显示器的 D3D11 设备。每次打开才申请桌面帧，关闭时不保留截图或捕获会话。
class CurtainGpu {
    static factory := 0
    static outputs := Map()

    static Reset() {
        this.outputs := Map()
        this.factory := 0
    }

    static ResetIfRemoved(device) {
        ; 异常处理期间仅做尽力检查，查询本身失败也要继续走 GDI+ 回退。
        try {
            if ComCall(39, device.dev, "Int") < 0 ; ID3D11Device::GetDeviceRemovedReason
                this.Reset()
        }
    }

    static Prepare() {
        ; 定时预热和首次打开都可能触发初始化。
        static preparing := false
        if preparing
            return
        preparing := true
        try this._PrepareDevices()
        finally preparing := false
    }

    static _PrepareDevices() {
        if this.factory && ComCall(13, this.factory, "Int") ; IDXGIFactory1::IsCurrent
            return
        this.Reset()
        ; 保持 COM 接口所在的系统 DLL 驻留。
        static dxgi := DllCall("LoadLibraryW", "Str", A_WinDir "\System32\dxgi.dll", "Ptr")
        static d3d := DllCall("LoadLibraryW", "Str", A_WinDir "\System32\d3d11.dll", "Ptr")
        if !dxgi || !d3d
            return
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "WStr", "{770AAE78-F26F-4DBA-A829-253C83D1B387}", "Ptr", iid)
        DllCall("dxgi\CreateDXGIFactory1", "Ptr", iid, "Ptr*", &p := 0, "HRESULT")
        factory := ComValue(13, p, 1)
        outputs := Map()
        loop {
            if ComCall(12, factory, "UInt", A_Index-1, "Ptr*", &p := 0, "Int") < 0
                break
            adapter := ComValue(13, p, 1)
            renderer := 0
            loop {
                if ComCall(7, adapter, "UInt", A_Index-1, "Ptr*", &p := 0, "Int") < 0
                    break
                output := ComValue(13, p, 1)
                desc := Buffer(96, 0)
                try {
                    ComCall(7, output, "Ptr", desc) ; DXGI_OUTPUT_DESC
                    if !NumGet(desc, 80, "Int")
                        continue
                    monitor := NumGet(desc, 88, "Ptr")
                    out1 := ComObjQuery(output, "{00CDDEA8-939B-4B83-A340-A685226666CC}")
                    if !renderer
                        renderer := CurtainGpu(adapter)
                    outputs[monitor] := {Device: renderer, Output: out1}
                } catch {
                    continue
                }
            }
        }
        this.outputs := outputs
        this.factory := factory
    }

    ; 所有输出先发起捕获，再逐一处理，避免串行等待多个刷新周期。
    static Begin(monitors) {
        sessions := Map()
        try this.Prepare()
        for mon in monitors {
            if !this.outputs.Has(mon.Handle)
                continue
            out := this.outputs[mon.Handle]
            try {
                desc := Buffer(96, 0)
                ComCall(7, out.Output, "Ptr", desc)
                if NumGet(desc, 88, "Ptr") != mon.Handle || !NumGet(desc, 80, "Int")
                    continue
                ComCall(22, out.Output, "Ptr", ComObjValue(out.Device.dev), "Ptr*", &p := 0)
                sessions[mon.Handle] := {Device: out.Device, Dup: ComValue(13, p, 1),
                    Rotation: NumGet(desc, 84, "UInt")}
            } catch {
                ; 远程会话、捕获名额耗尽等情况仅回退这一屏。
                this.ResetIfRemoved(out.Device)
                continue
            }
        }
        return sessions
    }

    __New(adapter) {
        DllCall("d3d11\D3D11CreateDevice", "Ptr", ComObjValue(adapter), "Int", 0, "Ptr", 0,
            "UInt", 0x20, "Ptr", 0, "UInt", 0, "UInt", 7, "Ptr*", &dev := 0,
            "UInt*", &level := 0, "Ptr*", &ctx := 0, "HRESULT")
        this.dev := ComValue(13, dev, 1)
        this.ctx := ComValue(13, ctx, 1)
        if level < 0xA000
            throw Error("D3D feature level 10.0 required")

        this.vertex := this._Shader("Vertex", true)
        this.reduce := this._Shader("Reduce")
        this.blur := this._Shader("Gaussian")
        this.finish := this._Shader("Glass")
        ; D3D11_SAMPLER_DESC: 双线性过滤，镜像延拓，禁用各向异性。
        sampler := Buffer(52, 0)
        NumPut("UInt", 0x15, "UInt", 2, "UInt", 2, "UInt", 2, sampler)
        NumPut("UInt", 1, "UInt", 1, sampler, 20)
        ComCall(23, this.dev, "Ptr", sampler, "Ptr*", &p := 0)
        this.sampler := ComValue(13, p, 1)
        cb := Buffer(24, 0)
        NumPut("UInt", 32, "UInt", 0, "UInt", 4, cb) ; D3D11_BIND_CONSTANT_BUFFER
        ComCall(3, this.dev, "Ptr", cb, "Ptr", 0, "Ptr*", &p := 0)
        this.params := ComValue(13, p, 1)
    }

    ; 借助 Windows 自带的编译器，AHK 源码和 Ahk2Exe 均不需要额外二进制文件。
    _Shader(entry, vertex := false) {
        static hlsl := "
        (
        Texture2D scene : register(t0);
        SamplerState mirrorSampler : register(s0);
        cbuffer Options : register(b0) {
            float2 texel;
            float2 direction;
            float sigma;
            float dim;
            float rotation;
            float reserved;
        };
        struct Varying { float4 pos : SV_Position; float2 uv : TEXCOORD; };
        Varying Vertex(uint id : SV_VertexID) {
            Varying o;
            o.uv = float2((id << 1) & 2, id & 2);
            o.pos = float4(o.uv * float2(2,-2) + float2(-1,1), 0, 1);
            return o;
        }
        float3 readAt(float2 uv) {
            return scene.SampleLevel(mirrorSampler, uv, 0).rgb;
        }
        float4 Reduce(Varying i) : SV_Target {
            float2 p = i.uv, stepUV = texel;
            if (rotation == 2) { p = float2(p.y,1-p.x); stepUV = texel.yx; }
            if (rotation == 3) p = 1-p;
            if (rotation == 4) { p = float2(1-p.y,p.x); stepUV = texel.yx; }
            float3 sum = 0;
            [unroll] for (int y = 0; y < 4; y++)
                [unroll] for (int x = 0; x < 4; x++)
                    sum += readAt(p + (float2(x,y)-1.5)*stepUV*0.25);
            return float4(sum/16, 1);
        }
        float4 Gaussian(Varying i) : SV_Target {
            float3 sum = readAt(i.uv);
            float weight = 1;
            float k = -0.5/(sigma*sigma);
            [loop] for (int j = 1; j <= ceil(3*sigma); j += 2) {
                float a = exp(k*j*j), b = exp(k*(j+1)*(j+1));
                float2 d = direction * texel * (j + b/(a+b));
                sum += (readAt(i.uv-d) + readAt(i.uv+d))*(a+b);
                weight += 2*(a+b);
            }
            return float4(sum/weight, 1);
        }
        float4 Glass(Varying i) : SV_Target {
            float3 c = readAt(i.uv);
            float luma = dot(c, float3(0.2126,0.7152,0.0722));
            c = lerp(luma.xxx,c,1.12);
            c = lerp(c,float3(10,14,22)/255,dim);
            float2 edge = i.uv - 0.5;
            c *= 1 - 0.30*dot(edge,edge);
            float grain = frac(52.9829189*frac(dot(i.pos.xy,float2(0.06711056,0.00583715))));
            return float4(c + (grain-0.5)*0.012, 1);
        }
        )"
        static compiler := DllCall("LoadLibraryW", "Str", A_WinDir "\System32\d3dcompiler_47.dll", "Ptr")
        if !compiler
            throw Error("D3DCompiler")
        DllCall("d3dcompiler_47\D3DCompile", "AStr", hlsl, "UPtr", StrLen(hlsl), "Ptr", 0,
            "Ptr", 0, "Ptr", 0, "AStr", entry, "AStr", vertex ? "vs_4_0" : "ps_4_0",
            "UInt", 0, "UInt", 0, "Ptr*", &p := 0, "Ptr", 0, "HRESULT")
        blob := ComValue(13, p, 1)
        ComCall(vertex ? 12 : 15, this.dev, "Ptr", ComCall(3, blob, "Ptr"), "UPtr", ComCall(4, blob, "UPtr"),
            "Ptr", 0, "Ptr*", &p := 0)
        return ComValue(13, p, 1)
    }

    ; D3D11_TEXTURE2D_DESC。中间图用半精度，避免多次模糊叠加量化误差。
    _Texture(w, h, flags, format := 87) {
        desc := Buffer(44, 0)
        NumPut("UInt", w, "UInt", h, "UInt", 1, "UInt", 1, "UInt", format, "UInt", 1, desc)
        if flags
            NumPut("UInt", flags, desc, 32)
        else
            NumPut("UInt", 3, "UInt", 0, "UInt", 0x20000, desc, 28) ; STAGING / CPU_READ
        ComCall(5, this.dev, "Ptr", desc, "Ptr", 0, "Ptr*", &p := 0)
        return ComValue(13, p, 1)
    }

    _Draw(shader, src, dst, w, h, params) {
        ctx := this.ctx
        ComCall(7, this.dev, "Ptr", ComObjValue(src), "Ptr", 0, "Ptr*", &srv := 0)
        srcView := ComValue(13, srv, 1)
        ComCall(9, this.dev, "Ptr", ComObjValue(dst), "Ptr", 0, "Ptr*", &rtv := 0)
        dstView := ComValue(13, rtv, 1)
        viewport := Buffer(24, 0)
        NumPut("Float", w, "Float", h, "Float", 0, "Float", 1, viewport, 8)
        ComCall(44, ctx, "UInt", 1, "Ptr", viewport, "Int") ; RSSetViewports
        ComCall(48, ctx, "Ptr", ComObjValue(this.params), "UInt", 0, "Ptr", 0, "Ptr", params,
            "UInt", 0, "UInt", 0, "Int") ; UpdateSubresource
        ComCall(33, ctx, "UInt", 1, "Ptr*", &rtv, "Ptr", 0, "Int") ; OMSetRenderTargets
        ComCall(8, ctx, "UInt", 0, "UInt", 1, "Ptr*", &srv, "Int") ; PSSetShaderResources
        ComCall(9, ctx, "Ptr", ComObjValue(shader), "Ptr", 0, "UInt", 0, "Int")
        ComCall(13, ctx, "UInt", 3, "UInt", 0, "Int") ; Draw
        ComCall(8, ctx, "UInt", 0, "UInt", 1, "Ptr*", &srv := 0, "Int")
    }

    _Capture(dup, mon, rotation) {
        info := Buffer(64, 0)
        ; 首次返回可能只有鼠标位置，此时桌面纹理尚未就绪。只等有效画面，限制总等待时间。
        deadline := DllCall("GetTickCount64", "Int64") + 80
        loop {
            remaining := deadline - DllCall("GetTickCount64", "Int64")
            if remaining <= 0
                throw Error("Desktop frame timeout")
            ComCall(8, dup, "UInt", remaining, "Ptr", info, "Ptr*", &p := 0) ; AcquireNextFrame
            frame := ComValue(13, p, 1)
            if NumGet(info, 0, "Int64") ; LastPresentTime
                break
            frame := 0
            ComCall(14, dup)
        }
        try {
            tex := ComObjQuery(frame, "{6F15AAF2-D208-4E89-9AB4-489535D34F9C}")
            desc := Buffer(44, 0)
            ComCall(10, tex, "Ptr", desc, "Int")
            tw := NumGet(desc, 0, "UInt"), th := NumGet(desc, 4, "UInt")
            swapped := rotation = 2 || rotation = 4
            if tw != (swapped ? mon.Height : mon.Width) || th != (swapped ? mon.Width : mon.Height)
                throw Error("Display changed")
            if NumGet(desc, 16, "UInt") != 87
                throw Error("Expected BGRA8")
            ; 复制到可采样的 GPU 纹理后立刻归还桌面帧。
            shot := this._Texture(tw, th, 8)
            ComCall(47, this.ctx, "Ptr", ComObjValue(shot), "Ptr", ComObjValue(tex), "Int")
        } finally {
            ComCall(14, dup) ; ReleaseFrame
        }
        return shot
    }

    Render(out, mon, radius, dim, bits) {
        shot := this._Capture(out.Dup, mon, out.Rotation)
        return this._Filter(shot, mon.Width, mon.Height, out.Rotation, radius, dim, bits)
    }

    _Filter(shot, w, h, rotation, radius, dim, bits) {
        ctx := this.ctx
        try {
            ; 半径越大越适合降采样。控制卷积开销，同时保持横竖方向的物理模糊范围一致。
            scale := Min(1, Min(1440, 19200 / radius) / Max(w, h))
            sw := Max(1, Round(w*scale)), sh := Max(1, Round(h*scale))
            sigma := Max(1, radius * Max(sw, sh) / 1920)
            params := Buffer(32, 0)
            NumPut("Float", 1/sw, "Float", 1/sh, params)
            NumPut("Float", sigma, "Float", dim/255, "Float", rotation, params, 16)
            a := this._Texture(sw, sh, 0x28, 10)
            b := this._Texture(sw, sh, 0x28, 10)
            ComCall(24, ctx, "UInt", 4, "Int") ; TRIANGLELIST
            ComCall(11, ctx, "Ptr", ComObjValue(this.vertex), "Ptr", 0, "UInt", 0, "Int")
            ComCall(10, ctx, "UInt", 0, "UInt", 1, "Ptr*", &s := ComObjValue(this.sampler), "Int")
            ComCall(16, ctx, "UInt", 0, "UInt", 1, "Ptr*", &cb := ComObjValue(this.params), "Int")
            this._Draw(this.reduce, shot, a, sw, sh, params)
            NumPut("Float", 1, "Float", 0, params, 8)
            this._Draw(this.blur, a, b, sw, sh, params)
            NumPut("Float", 0, "Float", 1, params, 8)
            this._Draw(this.blur, b, a, sw, sh, params)
            glass := this._Texture(w, h, 0x20)
            this._Draw(this.finish, a, glass, w, h, params)
            ComCall(33, ctx, "UInt", 0, "Ptr", 0, "Ptr", 0, "Int")
            this._Readback(glass, bits, w, h)
            return true
        } finally {
            ComCall(110, ctx, "Int") ; ClearState
        }
    }

    ; 只读回处理后的完整背景，沿用分层窗口、DPI 和原生分辨率时钟。
    _Readback(glass, bits, w, h) {
        staging := this._Texture(w, h, 0)
        ptr := ComObjValue(staging)
        ComCall(47, this.ctx, "Ptr", ptr, "Ptr", ComObjValue(glass), "Int")
        mapped := Buffer(16, 0)
        ComCall(14, this.ctx, "Ptr", ptr, "UInt", 0, "UInt", 1, "UInt", 0, "Ptr", mapped)
        try {
            src := NumGet(mapped, 0, "Ptr")
            pitch := NumGet(mapped, A_PtrSize, "UInt")
            if !src || pitch < w*4
                throw Error("Invalid texture pitch")
            if pitch = w*4
                DllCall("ntdll\RtlMoveMemory", "Ptr", bits, "Ptr", src, "UPtr", pitch*h)
            else
                loop h
                    DllCall("ntdll\RtlMoveMemory", "Ptr", bits+(A_Index-1)*w*4, "Ptr", src+(A_Index-1)*pitch, "UPtr", w*4)
        } finally {
            ComCall(15, this.ctx, "Ptr", ptr, "UInt", 0, "Int") ; Unmap
        }
    }
}
