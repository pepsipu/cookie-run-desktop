#include "SpineBridge.h"
#include <spine/extension.h>

void _spAtlasPage_createTexture(spAtlasPage* self, const char* path) {
    (void)self;
    (void)path;
}

void _spAtlasPage_disposeTexture(spAtlasPage* self) {
    (void)self;
}

char* _spUtil_readFile(const char* path, int* length) {
    return _spReadFile(path, length);
}

void CookieSpine_computeRegionWorldVertices(spRegionAttachment* attachment, spSlot* slot, float* vertices) {
    spRegionAttachment_computeWorldVertices(attachment, slot->bone, vertices, 0, 2);
}

void CookieSpine_computeMeshWorldVertices(spMeshAttachment* attachment, spSlot* slot, float* vertices) {
    spVertexAttachment_computeWorldVertices(SUPER(attachment), slot, 0, attachment->super.worldVerticesLength, vertices, 0, 2);
}

spAtlasRegion* CookieSpine_regionAtlasRegion(spRegionAttachment* attachment) {
    return (spAtlasRegion*)attachment->rendererObject;
}

spAtlasRegion* CookieSpine_meshAtlasRegion(spMeshAttachment* attachment) {
    return (spAtlasRegion*)attachment->rendererObject;
}

float CookieSpine_regionUV(spRegionAttachment* attachment, int index) {
    return attachment->uvs[index];
}

float CookieSpine_meshUV(spMeshAttachment* attachment, int index) {
    return attachment->uvs[index];
}

unsigned short CookieSpine_meshTriangle(spMeshAttachment* attachment, int index) {
    return attachment->triangles[index];
}

int CookieSpine_clippedVerticesCount(spSkeletonClipping* clipper) {
    return clipper->clippedVertices->size;
}

int CookieSpine_clippedUVsCount(spSkeletonClipping* clipper) {
    return clipper->clippedUVs->size;
}

int CookieSpine_clippedTrianglesCount(spSkeletonClipping* clipper) {
    return clipper->clippedTriangles->size;
}

float CookieSpine_clippedVertex(spSkeletonClipping* clipper, int index) {
    return clipper->clippedVertices->items[index];
}

float CookieSpine_clippedUV(spSkeletonClipping* clipper, int index) {
    return clipper->clippedUVs->items[index];
}

unsigned short CookieSpine_clippedTriangle(spSkeletonClipping* clipper, int index) {
    return clipper->clippedTriangles->items[index];
}
