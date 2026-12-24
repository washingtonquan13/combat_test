#include "people.h"
#include <godot_cpp/core/class_db.hpp>
#include <algorithm>
#include <cstring>
#include <vector>
using namespace godot;

PackedVector3Array PeopleMesh::skin(const PackedVector3Array &v, const PackedInt32Array &bones, const PackedFloat32Array &weights, const PackedFloat32Array &matrices, const Transform3D &x) {
	PackedVector3Array out;
	const int64_t n = v.size(), nb = matrices.size() / 12;
	ERR_FAIL_COND_V(bones.size() != n * 4 || weights.size() != n * 4, out);
	out.resize(n);
	const Vector3 *vp = v.ptr();
	const int32_t *b = bones.ptr();
	const float *w = weights.ptr(), *m = matrices.ptr();
	Vector3 *o = out.ptrw();
	for (int64_t i = 0; i < n; i++) {
		Vector3 s;
		for (int k = 0; k < 4; k++) {
			const float f = w[i * 4 + k];
			if (f <= 0 || b[i * 4 + k] < 0 || b[i * 4 + k] >= nb) continue;
			const float *q = m + b[i * 4 + k] * 12;
			const Vector3 p = vp[i];
			s += Vector3(q[0] * p.x + q[1] * p.y + q[2] * p.z + q[3], q[4] * p.x + q[5] * p.y + q[6] * p.z + q[7], q[8] * p.x + q[9] * p.y + q[10] * p.z + q[11]) * f;
		}
		o[i] = x.xform(s);
	}
	return out;
}

struct Node { float lo[3]; int32_t first; float hi[3]; int32_t count; }; // count 0: children first and first + 1
struct Tri { Vector3 lo, hi, mid; int32_t id; };

Array PeopleMesh::tree(const PackedVector3Array &v, const PackedInt32Array &idx, const PackedVector3Array &colours) {
	Array res;
	const int n = int(idx.size() / 3);
	ERR_FAIL_COND_V(n == 0 || colours.size() != n, res);
	std::vector<Tri> t(n);
	for (int i = 0; i < n; i++) {
		for (int k = 0; k < 3; k++) ERR_FAIL_COND_V(idx[i * 3 + k] < 0 || idx[i * 3 + k] >= v.size(), res);
		const Vector3 a = v[idx[i * 3]], b = v[idx[i * 3 + 1]], c = v[idx[i * 3 + 2]];
		t[i] = { a.min(b).min(c), a.max(b).max(c), (a + b + c) / 3.0f, i };
	}
	std::vector<Node> nodes(1);
	struct Job { int node, a, b; };
	std::vector<Job> jobs{ { 0, 0, n } };
	while (!jobs.empty()) {
		const Job j = jobs.back();
		jobs.pop_back();
		Vector3 lo(1e9, 1e9, 1e9), hi = -lo, ml = lo, mh = hi;
		for (int i = j.a; i < j.b; i++) { lo = lo.min(t[i].lo); hi = hi.max(t[i].hi); ml = ml.min(t[i].mid); mh = mh.max(t[i].mid); }
		Node &d = nodes[j.node];
		for (int k = 0; k < 3; k++) { d.lo[k] = lo[k] - 1e-5f; d.hi[k] = hi[k] + 1e-5f; }
		d.first = j.a;
		d.count = j.b - j.a;
		if (d.count <= 4) continue;
		const int ax = (mh - ml).max_axis_index();
		if (mh[ax] - ml[ax] < 1e-7f) continue;
		// cut where the summed surface is least, out of 12 places
		int mid = -1;
		float best = 1e30f;
		for (int c = 1; c < 12; c++) {
			const float at = ml[ax] + (mh[ax] - ml[ax]) * c / 12.0f;
			Vector3 l0(1e9, 1e9, 1e9), h0 = -l0, l1 = l0, h1 = h0;
			int k0 = 0, k1 = 0;
			for (int i = j.a; i < j.b; i++)
				if (t[i].mid[ax] < at) { l0 = l0.min(t[i].lo); h0 = h0.max(t[i].hi); k0++; } else { l1 = l1.min(t[i].lo); h1 = h1.max(t[i].hi); k1++; }
			if (!k0 || !k1) continue;
			auto area = [](const Vector3 &s) { return s.x * s.y + s.y * s.z + s.z * s.x; };
			const float cost = area(h0 - l0) * k0 + area(h1 - l1) * k1;
			if (cost < best) { best = cost; mid = c; }
		}
		int m;
		if (mid < 0) continue;
		const float at = ml[ax] + (mh[ax] - ml[ax]) * mid / 12.0f;
		m = int(std::partition(t.begin() + j.a, t.begin() + j.b, [&](const Tri &q) { return q.mid[ax] < at; }) - t.begin());
		if (m == j.a || m == j.b) continue;
		const int c = int(nodes.size());
		d.first = c;
		d.count = 0;
		nodes.resize(c + 2); // d is no longer valid
		jobs.push_back({ c, j.a, m });
		jobs.push_back({ c + 1, m, j.b });
	}
	PackedByteArray nb, tb;
	nb.resize(nodes.size() * sizeof(Node));
	memcpy(nb.ptrw(), nodes.data(), nb.size());
	tb.resize(int64_t(n) * 48);
	float *o = (float *)tb.ptrw();
	for (int i = 0; i < n; i++, o += 12) {
		const int q = t[i].id;
		const Vector3 a = v[idx[q * 3]], e = v[idx[q * 3 + 1]] - a, f = v[idx[q * 3 + 2]] - a, c = colours[q];
		const float x[12] = { a.x, a.y, a.z, c.x, e.x, e.y, e.z, c.y, f.x, f.y, f.z, c.z };
		memcpy(o, x, 48);
	}
	res.push_back(nb);
	res.push_back(tb);
	return res;
}

void PeopleMesh::_bind_methods() {
	ClassDB::bind_method(D_METHOD("skin", "vertices", "bones", "weights", "matrices", "transform"), &PeopleMesh::skin);
	ClassDB::bind_method(D_METHOD("tree", "vertices", "indices", "colours"), &PeopleMesh::tree);
}
