{ lib
, ...
}:
# let cfg = config.multi-service;
# in
{
  options.multi-service = {
    user = lib.mkOption {
      type = lib.types.str;
    };
    port = lib.mkOption {
      type = lib.types.port;
    };
  };
  config = { };

}
