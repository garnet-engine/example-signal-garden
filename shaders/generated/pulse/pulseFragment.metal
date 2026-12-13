#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

struct PulseParameters_std140
{
    float remaining;
};

struct _Array_std140_matrix_float_4_4_32
{
    float4x4 data[32];
};

struct _Array_std140_vector_float_4_23
{
    float4 data[23];
};

struct _Array_std140_matrix_float_4_4_128
{
    float4x4 data[128];
};

struct _Array_std140_vector_float_4_6
{
    float4 data[6];
};

struct _Array_std140_vector_float_4_8
{
    float4 data[8];
};

struct _Array_std140_vector_float_4_48
{
    float4 data[48];
};

struct _Array_std140_vector_float_4_15
{
    float4 data[15];
};

struct _Array_std140_vector_float_4_2
{
    float4 data[2];
};

struct Draw3D_std140
{
    float4x4 viewProjection;
    _Array_std140_matrix_float_4_4_32 models;
    float4 tint;
    float4 material;
    float4 attributes;
    float4 uvU;
    float4 uvV;
    _Array_std140_vector_float_4_23 environment;
    float4 options;
    float4x4 shadowView;
    float4 shadow;
    _Array_std140_matrix_float_4_4_128 joints;
    float4 physical;
    float4 emission;
    float4 mapFlags;
    _Array_std140_vector_float_4_6 diffuseProbe;
    _Array_std140_vector_float_4_8 spotCones;
    _Array_std140_vector_float_4_48 boundShadow;
    float4 outline;
    float4 clipPlane;
    float4x4 inverseViewProjection;
    float4 sceneDepthParams;
    _Array_std140_vector_float_4_15 cascadeShadow;
    _Array_std140_vector_float_4_2 sceneEnv;
    float4 lightmap;
    float4 lightmapRect;
    float4x4 previousViewProjection;
    float4x4 previousModel;
    float4 probeBoundsMin;
    float4 probeBoundsMax;
    float4 probeGrid;
    float4 clusterParams;
    float4 reflectionBoundsMin;
    float4 reflectionBoundsMax;
    float4 reflectionOrigin;
    _Array_std140_vector_float_4_2 morphWeights;
    float4 morphParams;
    float4 clusterGridParams;
    float4 clusterDepthParams;
    float4 clusterViewZ;
    float4 instanceParams;
};

struct pulseFragment_out
{
    float4 entryPointParam_pulseFragment [[color(0)]];
};

struct pulseFragment_in
{
    float3 input_objectPosition [[user(locn4)]];
};

fragment pulseFragment_out pulseFragment(pulseFragment_in in [[stage_in]], constant Draw3D_std140& draw [[buffer(2)]], constant PulseParameters_std140& parameters [[buffer(9)]])
{
    pulseFragment_out out = {};
    float opacity = fast::clamp(parameters.remaining, 0.0, 1.0) * (0.4199999868869781494140625 + (0.550000011920928955078125 * (0.550000011920928955078125 + (0.449999988079071044921875 * sin((19.0 * in.input_objectPosition.x) + 0.89999997615814208984375)))));
    out.entryPointParam_pulseFragment = float4(draw.tint.xyz * opacity, opacity);
    return out;
}

