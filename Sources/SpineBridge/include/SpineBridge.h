#ifndef COOKIE_DESKTOP_SPINE_BRIDGE_H
#define COOKIE_DESKTOP_SPINE_BRIDGE_H

#include <spine/spine.h>
#include <spine/SkeletonClipping.h>

void CookieSpine_computeRegionWorldVertices(spRegionAttachment* attachment, spSlot* slot, float* vertices);
void CookieSpine_computeMeshWorldVertices(spMeshAttachment* attachment, spSlot* slot, float* vertices);

spAtlasRegion* CookieSpine_regionAtlasRegion(spRegionAttachment* attachment);
spAtlasRegion* CookieSpine_meshAtlasRegion(spMeshAttachment* attachment);

float CookieSpine_regionUV(spRegionAttachment* attachment, int index);
float CookieSpine_meshUV(spMeshAttachment* attachment, int index);
unsigned short CookieSpine_meshTriangle(spMeshAttachment* attachment, int index);

int CookieSpine_clippedVerticesCount(spSkeletonClipping* clipper);
int CookieSpine_clippedUVsCount(spSkeletonClipping* clipper);
int CookieSpine_clippedTrianglesCount(spSkeletonClipping* clipper);
float CookieSpine_clippedVertex(spSkeletonClipping* clipper, int index);
float CookieSpine_clippedUV(spSkeletonClipping* clipper, int index);
unsigned short CookieSpine_clippedTriangle(spSkeletonClipping* clipper, int index);

#endif
