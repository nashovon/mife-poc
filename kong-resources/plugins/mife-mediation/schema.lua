local typedefs = require "kong.db.schema.typedefs"

return {
  name = "mife-mediation",
  fields = {
    {
      config = {
        type = "record",
        fields = {
          { sb_secret_key = { type = "string", default = "mife-sb-secret-key" } },
          { is_internal = { type = "boolean", default = false } },
        },
      },
    },
  },
}
