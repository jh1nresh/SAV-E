import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import {
  ChinaPlaceResolverConfigurationError,
  ChinaPlaceResolverInputError,
  defaultChinaPlaceTypes,
  normalizeAmapPhotoUrls,
  normalizeChinaPlaceResolveRequest,
  resolveChinaPlace,
} from "./chinaPlaceResolver.js";

const restaurant = {
  id: "B0FFFAKEQINGDAO",
  name: "柳州肥姨妈大骨螺蛳粉(青大店)",
  address: "香港东路18号6号楼3号1层",
  location: "120.421421,36.064812",
  type: "餐饮服务;中餐厅",
};

const attraction = {
  id: "B00155L4P7",
  name: "豫园",
  address: "福佑路168号",
  location: "121.492112,31.227236",
  type: "风景名胜;风景名胜;公园广场",
};

const hotel = {
  id: "B00155HOTEL1",
  name: "上海和平饭店",
  address: "南京东路20号",
  location: "121.490317,31.240013",
  type: "住宿服务;宾馆酒店;五星级宾馆",
};

test("normalizes a bounded authenticated China place query", () => {
  assert.deepEqual(normalizeChinaPlaceResolveRequest({
    query: "  柳州肥姨妈大骨螺蛳粉(青大店)   金家岭街道香港东路18号  ",
    provider: "china",
  }), {
    query: "柳州肥姨妈大骨螺蛳粉(青大店) 金家岭街道香港东路18号",
    provider: "china",
  });
  assert.throws(() => normalizeChinaPlaceResolveRequest({ query: "" }), ChinaPlaceResolverInputError);
  assert.throws(
    () => normalizeChinaPlaceResolveRequest({ query: "青岛", provider: "arbitrary" }),
    ChinaPlaceResolverInputError,
  );
});

test("prefers international Amap WGS84 results for the unified MapKit surface", async () => {
  const requested: URL[] = [];
  const result = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: `${restaurant.name} ${restaurant.address}` }),
    {
      usageAuthorized: true,
      internationalApiKey: "international-test-key",
      domesticApiKey: "domestic-test-key",
      fetcher: async (input) => {
        requested.push(new URL(String(input)));
        return Response.json({ status: "1", info: "OK", pois: [restaurant] });
      },
    },
  );

  assert.equal(requested.length, 1);
  assert.equal(requested[0]?.hostname, "sg-restapi.opnavi.com");
  assert.equal(requested[0]?.searchParams.get("key"), "international-test-key");
  assert.equal(requested[0]?.searchParams.get("types"), defaultChinaPlaceTypes);
  assert.equal(result.matches[0]?.coordinateSystem, "WGS84");
  assert.equal(result.matches[0]?.provider, "amap");
  assert.equal(result.matches[0]?.name, restaurant.name);
  assert.equal(result.matches[0]?.latitude, 36.064812);
  assert.match(result.matches[0]?.mapURL ?? "", /^https:\/\/uri\.amap\.com\/marker\?/);
});

test("resolves Mainland China attractions, hotels, restaurants, and general POIs without 050000 hardcode", async () => {
  const requested: URL[] = [];
  const fetcher: typeof fetch = async (input) => {
    const url = new URL(String(input));
    requested.push(url);
    const typeFilter = url.searchParams.get("types");
    if (typeFilter === "110000") return Response.json({ status: "1", info: "OK", pois: [attraction] });
    if (typeFilter === "100000") return Response.json({ status: "1", info: "OK", pois: [hotel] });
    if (typeFilter === "050000") return Response.json({ status: "1", info: "OK", pois: [restaurant] });
    return Response.json({ status: "1", info: "OK", pois: [attraction, hotel, restaurant] });
  };
  const config = {
    usageAuthorized: true,
    internationalApiKey: "international-test-key",
    fetcher,
  };

  const general = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: "上海外滩" }),
    config,
  );
  assert.equal(requested[0]?.searchParams.get("types"), defaultChinaPlaceTypes);
  assert.deepEqual(general.matches.map((m) => m.name), ["豫园", "上海和平饭店", restaurant.name]);

  const scenic = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: "豫园", category: "attraction" }),
    config,
  );
  assert.equal(requested[1]?.searchParams.get("types"), "110000");
  assert.equal(scenic.matches[0]?.name, "豫园");

  const lodging = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: "和平饭店", category: "hotel" }),
    config,
  );
  assert.equal(requested[2]?.searchParams.get("types"), "100000");
  assert.equal(lodging.matches[0]?.name, "上海和平饭店");

  const dining = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: restaurant.name, category: "restaurant" }),
    config,
  );
  assert.equal(requested[3]?.searchParams.get("types"), "050000");
  assert.equal(dining.matches[0]?.name, restaurant.name);

  const multi = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: "上海", types: ["050000", "110000", "100000", "110000"] }),
    config,
  );
  assert.equal(requested[4]?.searchParams.get("types"), "050000|110000|100000");
  assert.equal(multi.matches.length, 3);

  assert.throws(
    () => normalizeChinaPlaceResolveRequest({ query: "上海", category: "unknown" }),
    ChinaPlaceResolverInputError,
  );
  assert.throws(
    () => normalizeChinaPlaceResolveRequest({ query: "上海", types: "050000|bad" }),
    ChinaPlaceResolverInputError,
  );
});

test("falls back to domestic GCJ-02 without relabeling it as MapKit-safe", async () => {
  const requestedHosts: string[] = [];
  const result = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: restaurant.name }),
    {
      usageAuthorized: true,
      internationalApiKey: "international-test-key",
      domesticApiKey: "domestic-test-key",
      fetcher: async (input) => {
        const url = new URL(String(input));
        requestedHosts.push(url.hostname);
        if (url.hostname === "sg-restapi.opnavi.com") {
          return Response.json({ status: "0", info: "INSUFFICIENT_PRIVILEGES", pois: [] });
        }
        return Response.json({ status: "1", info: "OK", pois: [restaurant] });
      },
    },
  );

  assert.deepEqual(requestedHosts, ["sg-restapi.opnavi.com", "restapi.amap.com"]);
  assert.equal(result.matches[0]?.coordinateSystem, "GCJ-02");
  assert.equal(result.matches[0]?.longitude, 120.421421);
});

test("rejects malformed provider data and missing server credentials", async () => {
  await assert.rejects(
    resolveChinaPlace(normalizeChinaPlaceResolveRequest({ query: restaurant.name }), { usageAuthorized: true }),
    ChinaPlaceResolverConfigurationError,
  );
  await assert.rejects(
    resolveChinaPlace(normalizeChinaPlaceResolveRequest({ query: restaurant.name }), {
      domesticApiKey: "domestic-test-key",
    }),
    ChinaPlaceResolverConfigurationError,
  );
  const result = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: restaurant.name }),
    {
      usageAuthorized: true,
      domesticApiKey: "domestic-test-key",
      fetcher: async () => Response.json({
        status: "1",
        pois: [
          { ...restaurant, location: "not-a-coordinate" },
          { ...restaurant, id: "", location: "120.4,36.0" },
          { ...restaurant, location: "181,36.0" },
        ],
      }),
    },
  );
  assert.deepEqual(result.matches, []);
});

test("server exposes the place resolver only after bearer account resolution", async () => {
  const server = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const authIndex = server.indexOf("const userId = await resolveUserId(request)");
  const routeIndex = server.indexOf('resource === "place-resolve"');
  assert.ok(authIndex >= 0);
  assert.ok(routeIndex > authIndex);
  assert.match(server, /handlePlaceResolve\(request, response, userId\)/);
  assert.match(server, /"coordinate_system"/);
  assert.match(server, /"location_provider"/);
  assert.match(server, /"provider_place_id"/);
  assert.match(server, /"provider_map_url"/);
});

test("supports non-food POIs (Shanghai Disneyland, hotels, shopping), preserves near bias, and returns pname/cityname", async () => {
  const normalized = normalizeChinaPlaceResolveRequest({
    query: "上海迪士尼乐园",
    provider: "china",
    near: { latitude: 31.1434, longitude: 121.6579 },
  });
  assert.deepEqual(normalized, {
    query: "上海迪士尼乐园",
    provider: "china",
    near: { latitude: 31.1434, longitude: 121.6579 },
  });
  assert.throws(
    () => normalizeChinaPlaceResolveRequest({ query: "上海", near: { latitude: 0, longitude: 0 } }),
    ChinaPlaceResolverInputError,
  );
  assert.throws(
    () => normalizeChinaPlaceResolveRequest({ query: "上海", near: { latitude: 95, longitude: 121 } }),
    ChinaPlaceResolverInputError,
  );

  let capturedURL: URL | undefined;
  const result = await resolveChinaPlace(normalized, {
    usageAuthorized: true,
    domesticApiKey: "domestic-test-key",
    fetcher: async (input) => {
      capturedURL = new URL(String(input));
      return Response.json({
        status: "1",
        info: "OK",
        pois: [
          {
            id: "B0FFREMOTE",
            name: "迪士尼商店(北京三里屯店)",
            pname: "北京市",
            cityname: "北京市",
            adname: "朝阳区",
            address: "三里屯路19号",
            location: "116.4551,39.9369",
            type: "购物服务;专卖店",
          },
          {
            id: "B0FFDISNEYSH",
            name: "上海迪士尼度假区",
            pname: "上海市",
            cityname: [],
            adname: "浦东新区",
            address: [],
            location: "121.667003,31.141337",
            type: "风景名胜;风景名胜;主题乐园",
          },
          {
            id: "B0FFHOTELSH",
            name: "上海玩具总动员酒店",
            pname: "上海市",
            cityname: "上海市",
            adname: "浦东新区",
            address: "申迪西路360号",
            location: "121.654012,31.145678",
            type: "住宿服务;宾馆酒店;四星级宾馆",
          },
        ],
      });
    },
  });

  assert.ok(capturedURL);
  assert.equal(capturedURL?.searchParams.get("types"), defaultChinaPlaceTypes);
  assert.match(defaultChinaPlaceTypes, /050000/);
  assert.match(defaultChinaPlaceTypes, /100000/);
  assert.match(defaultChinaPlaceTypes, /110000/);
  assert.match(defaultChinaPlaceTypes, /060000/);
  assert.match(defaultChinaPlaceTypes, /150000/);
  assert.equal(capturedURL?.searchParams.get("location"), "121.6579,31.1434");
  assert.equal(capturedURL?.searchParams.get("region"), "上海市");
  assert.equal(capturedURL?.searchParams.get("city_limit"), "false");

  // Nearby Pudong POIs rank ahead of the distant Beijing POI when `near` is in Shanghai.
  assert.equal(result.matches.length, 3);
  assert.equal(result.matches[0]?.id, "B0FFHOTELSH");
  assert.equal(result.matches[1]?.id, "B0FFDISNEYSH");
  assert.equal(result.matches[1]?.pname, "上海市");
  assert.equal(result.matches[1]?.cityname, "上海市");
  assert.equal(result.matches[1]?.address, "上海市浦东新区");
  assert.equal(result.matches[2]?.id, "B0FFREMOTE");
  assert.equal(result.matches[2]?.pname, "北京市");
  assert.equal(result.matches[2]?.cityname, "北京市");
});

test("extracts validated https:// AMap photoUrls and drops non-AMap or private hosts", async () => {
  assert.deepEqual(
    normalizeAmapPhotoUrls([
      { url: "http://store.is.autonavi.com/showpic/pic1.jpg" },
      { url: "https://aos-comment.amap.com/img/pic2.jpg" },
      { url: "http://store.is.autonavi.com/showpic/pic1.jpg" }, // duplicate
      { url: "https://127.0.0.1/secret.jpg" },
      { url: "https://evil.example/phish.jpg" },
      { url: "http://user:pass@store.is.autonavi.com/pic3.jpg" },
      { url: "javascript:alert(1)" },
    ]),
    [
      "https://store.is.autonavi.com/showpic/pic1.jpg",
      "https://aos-comment.amap.com/img/pic2.jpg",
    ],
  );

  const result = await resolveChinaPlace(
    normalizeChinaPlaceResolveRequest({ query: "大壺春" }),
    {
      usageAuthorized: true,
      domesticApiKey: "domestic-test-key",
      fetcher: async (input) => {
        const url = new URL(String(input));
        assert.equal(url.searchParams.get("show_fields"), "photos");
        return Response.json({
          status: "1",
          pois: [
            {
              ...restaurant,
              photos: [
                { url: "http://store.is.autonavi.com/showpic/storefront.jpg" },
                { url: "https://evil.example/skip.jpg" },
              ],
            },
          ],
        });
      },
    },
  );
  assert.deepEqual(result.matches[0]?.photoUrls, [
    "https://store.is.autonavi.com/showpic/storefront.jpg",
  ]);
});
