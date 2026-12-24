#include "room.hpp"

#include "client.hpp"
#include "wire.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <string>

/**
 * Usings
 */
using godot::Array;
using godot::Dictionary;
using godot::Quaternion;
using godot::String;
using godot::Variant;
using godot::Vector3;

namespace
{
    // A pose may come as arrays, [x, y, z] and [x, y, z, w]: a script gets a Vector3 and a Quaternion
    void pose(Dictionary &data)
    {
        for (const char *name : {"position", "velocity"})
        {
            if (data.get(name, Variant()).get_type() == Variant::ARRAY)
            {
                Array values = data[name];

                if (values.size() == 3)
                {
                    data[name] = Vector3(values[0], values[1], values[2]);
                }
            }
        }

        if (data.get("rotation", Variant()).get_type() == Variant::ARRAY)
        {
            Array values = data["rotation"];

            if (values.size() == 4)
            {
                data["rotation"] = Quaternion(values[0], values[1], values[2], values[3]);
            }
        }
    }

    float number(const Dictionary &options, const char *name, float fallback)
    {
        Variant value = options.get(name, Variant());

        return value.get_type() == Variant::FLOAT || value.get_type() == Variant::INT ? static_cast<float>(static_cast<double>(value)) : fallback;
    }

    void vector(const Dictionary &options, const char *name, float out[3])
    {
        if (options.get(name, Variant()).get_type() == Variant::VECTOR3)
        {
            Vector3 value = options[name];

            out[0] = value.x;
            out[1] = value.y;
            out[2] = value.z;
        }
    }
} // namespace

void AnsekaiRoom::attach(AnsekaiClient *owner, uint64_t handle)
{
    owner_ = owner;
    handle_ = handle;
}

void AnsekaiRoom::detach()
{
    owner_ = nullptr;
}

ansekai_client *AnsekaiRoom::native() const
{
    return owner_ ? owner_->native() : nullptr;
}

void AnsekaiRoom::on_event(void *user, const ansekai_room_event *event)
{
    // A handler of the game may free the client and with it the last hold on this room
    godot::Ref<AnsekaiRoom> room(static_cast<AnsekaiRoom *>(user));
    Variant data = ansekai_godot::from_json(event->data);

    switch (event->type)
    {
    case ANSEKAI_ROOM_JOINED:
    {
        Dictionary joined = data;

        room->joined_ = true;
        room->emit_signal("joined", joined.get("info", Variant()), joined.get("players", godot::Array()));
        break;
    }
    case ANSEKAI_ROOM_MESSAGE:
        room->emit_signal("message", data);
        break;
    case ANSEKAI_ROOM_STATE:
        room->emit_signal("state_changed", data);
        break;
    case ANSEKAI_ROOM_CLOSED:
    {
        Dictionary closed = data;

        room->end();
        room->emit_signal("closed", closed.get("reason", String()), closed.get("result", Variant()));
        break;
    }
    case ANSEKAI_ROOM_KICKED:
        room->end();
        room->emit_signal("kicked");
        break;
    case ANSEKAI_ROOM_LOST:
        room->end();
        room->emit_signal("lost");
        break;
    case ANSEKAI_ROOM_FAILED:
        room->end();
        room->emit_signal("failed", event->error ? String::utf8(event->error) : String("network_error"));
        break;
    case ANSEKAI_ROOM_SYNC_SPAWNED:
    {
        Dictionary spawned = data;

        pose(spawned);
        room->others_[spawned.get("object", 0)] = spawned;
        room->emit_signal("sync_spawned", spawned);
        break;
    }
    case ANSEKAI_ROOM_SYNC_DESPAWNED:
    {
        Variant object = Dictionary(data).get("object", 0);

        room->others_.erase(object);
        room->emit_signal("sync_despawned", object);
        break;
    }
    case ANSEKAI_ROOM_SYNC_CORRECTED:
    {
        Dictionary corrected = data;

        pose(corrected);
        room->emit_signal("sync_corrected", corrected);
        break;
    }
    case ANSEKAI_ROOM_SYNC_AUTHORITY:
    {
        Dictionary held = data;

        pose(held);
        room->emit_signal("sync_authority", held);
        break;
    }
    default:
        break;
    }
}

int64_t AnsekaiRoom::get_handle() const
{
    return static_cast<int64_t>(handle_);
}

godot::Ref<AnsekaiRequest> AnsekaiRoom::send(const Variant &message)
{
    if (!owner_)
    {
        godot::Ref<AnsekaiRequest> request;

        request.instantiate();
        request->fail_later("room_not_found");
        return request;
    }

    std::string text = ansekai_godot::to_json(message).utf8().get_data();
    uint64_t handle = handle_;

    return owner_->begin(false, [handle, text](ansekai_client *client, ansekai_callback done, void *user) { return ansekai_room_send(client, handle, text.c_str(), done, user); });
}

bool AnsekaiRoom::input(const Variant &message)
{
    ansekai_client *client = native();

    return client && ansekai_room_input(client, handle_, ansekai_godot::to_json(message).utf8().get_data()) != 0;
}

void AnsekaiRoom::leave()
{
    end();

    if (ansekai_client *client = native())
    {
        ansekai_room_leave(client, handle_);
    }
}

void AnsekaiRoom::end()
{
    joined_ = false;
    ended_ = true;
    others_.clear();
}

bool AnsekaiRoom::is_joined() const
{
    return joined_;
}

bool AnsekaiRoom::is_ended() const
{
    return ended_;
}

godot::Ref<AnsekaiRequest> AnsekaiRoom::sync_spawn(const Dictionary &options)
{
    if (!owner_)
    {
        godot::Ref<AnsekaiRequest> request;

        request.instantiate();
        request->fail_later("room_not_found");
        return request;
    }

    ansekai_sync_options made;
    String kind = options.get("shape", "capsule");

    ansekai_sync_options_init(&made);
    made.shape = kind == "sphere" ? ANSEKAI_SHAPE_SPHERE : kind == "box" ? ANSEKAI_SHAPE_BOX : ANSEKAI_SHAPE_CAPSULE;
    made.radius = number(options, "radius", made.radius);
    made.height = number(options, "height", made.height);
    made.max_speed = number(options, "max_speed", made.max_speed);
    made.step = number(options, "step", made.step);
    made.skin = number(options, "skin", made.skin);
    vector(options, "size", made.box);
    vector(options, "center", made.center);
    vector(options, "position", made.position);

    if (options.get("rotation", Variant()).get_type() == Variant::QUATERNION)
    {
        Quaternion rotation = options["rotation"];

        made.rotation[0] = rotation.x;
        made.rotation[1] = rotation.y;
        made.rotation[2] = rotation.z;
        made.rotation[3] = rotation.w;
    }

    // The texts live until the SDK copied them, when ansekai_sync_spawn returns
    std::string prefab = String(options.get("prefab", "")).utf8().get_data();
    std::string data = options.has("data") ? ansekai_godot::to_json(options["data"]).utf8().get_data() : "";
    uint64_t handle = handle_;

    return owner_->begin(false, [handle, made, prefab, data](ansekai_client *client, ansekai_callback done, void *user) mutable
    {
        made.prefab = prefab.empty() ? nullptr : prefab.c_str();
        made.data = data.empty() ? nullptr : data.c_str();
        return ansekai_sync_spawn(client, handle, &made, done, user);
    });
}

godot::Ref<AnsekaiRequest> AnsekaiRoom::sync_despawn(int64_t object)
{
    if (!owner_)
    {
        godot::Ref<AnsekaiRequest> request;

        request.instantiate();
        request->fail_later("room_not_found");
        return request;
    }

    uint64_t handle = handle_;

    return owner_->begin(false, [handle, object](ansekai_client *client, ansekai_callback done, void *user)
    {
        return ansekai_sync_despawn(client, handle, static_cast<uint32_t>(object), done, user);
    });
}

bool AnsekaiRoom::sync_move(int64_t object, const Vector3 &position, const Quaternion &rotation, const Vector3 &velocity)
{
    ansekai_client *client = native();
    const float at[3] = {position.x, position.y, position.z};
    const float turned[4] = {rotation.x, rotation.y, rotation.z, rotation.w};
    const float speed[3] = {velocity.x, velocity.y, velocity.z};

    return client && ansekai_sync_move(client, handle_, static_cast<uint32_t>(object), at, turned, speed) != 0;
}

Dictionary AnsekaiRoom::sync_sample(int64_t object, double time) const
{
    ansekai_client *client = native();
    float at[3];
    float turned[4];
    float speed[3];
    Dictionary pose;

    if (client && ansekai_sync_sample(client, handle_, static_cast<uint32_t>(object), time, at, turned, speed) != 0)
    {
        pose["position"] = Vector3(at[0], at[1], at[2]);
        pose["rotation"] = Quaternion(turned[0], turned[1], turned[2], turned[3]);
        pose["velocity"] = Vector3(speed[0], speed[1], speed[2]);
    }

    return pose;
}

Dictionary AnsekaiRoom::sync_objects() const
{
    return others_.duplicate();
}

Dictionary AnsekaiRoom::state() const
{
    ansekai_client *client = native();

    if (!client)
    {
        return Dictionary();
    }

    std::string text(ansekai_room_state(client, handle_, nullptr, 0), '\0');

    if (text.empty())
    {
        return Dictionary();
    }

    ansekai_room_state(client, handle_, text.data(), text.size());
    return ansekai_godot::from_json(text.c_str());
}

double AnsekaiRoom::time() const
{
    ansekai_client *client = native();

    return client ? ansekai_room_time(client, handle_) : 0.0;
}

double AnsekaiRoom::render_time(double delay) const
{
    ansekai_client *client = native();

    return client ? ansekai_room_render_time(client, handle_, delay) : 0.0;
}

double AnsekaiRoom::ping() const
{
    ansekai_client *client = native();

    return client ? ansekai_room_ping(client, handle_) : -1.0;
}

String AnsekaiRoom::protocol() const
{
    ansekai_client *client = native();
    const char *name = client ? ansekai_room_protocol(client, handle_) : nullptr;

    return name ? String::utf8(name) : String();
}

void AnsekaiRoom::_bind_methods()
{
    godot::ClassDB::bind_method(godot::D_METHOD("get_handle"), &AnsekaiRoom::get_handle);
    godot::ClassDB::bind_method(godot::D_METHOD("send", "message"), &AnsekaiRoom::send);
    godot::ClassDB::bind_method(godot::D_METHOD("input", "message"), &AnsekaiRoom::input);
    godot::ClassDB::bind_method(godot::D_METHOD("leave"), &AnsekaiRoom::leave);
    godot::ClassDB::bind_method(godot::D_METHOD("state"), &AnsekaiRoom::state);
    godot::ClassDB::bind_method(godot::D_METHOD("time"), &AnsekaiRoom::time);
    godot::ClassDB::bind_method(godot::D_METHOD("render_time", "delay"), &AnsekaiRoom::render_time, DEFVAL(0.0));
    godot::ClassDB::bind_method(godot::D_METHOD("ping"), &AnsekaiRoom::ping);
    godot::ClassDB::bind_method(godot::D_METHOD("protocol"), &AnsekaiRoom::protocol);
    godot::ClassDB::bind_method(godot::D_METHOD("is_joined"), &AnsekaiRoom::is_joined);
    godot::ClassDB::bind_method(godot::D_METHOD("is_ended"), &AnsekaiRoom::is_ended);
    godot::ClassDB::bind_method(godot::D_METHOD("sync_spawn", "options"), &AnsekaiRoom::sync_spawn);
    godot::ClassDB::bind_method(godot::D_METHOD("sync_despawn", "object"), &AnsekaiRoom::sync_despawn);
    godot::ClassDB::bind_method(godot::D_METHOD("sync_move", "object", "position", "rotation", "velocity"), &AnsekaiRoom::sync_move, DEFVAL(Vector3()));
    godot::ClassDB::bind_method(godot::D_METHOD("sync_sample", "object", "time"), &AnsekaiRoom::sync_sample);
    godot::ClassDB::bind_method(godot::D_METHOD("sync_objects"), &AnsekaiRoom::sync_objects);

    ADD_PROPERTY(godot::PropertyInfo(Variant::INT, "handle"), "", "get_handle");
    ADD_SIGNAL(godot::MethodInfo("joined", godot::PropertyInfo(Variant::NIL, "info"), godot::PropertyInfo(Variant::ARRAY, "players")));
    ADD_SIGNAL(godot::MethodInfo("message", godot::PropertyInfo(Variant::NIL, "data")));
    ADD_SIGNAL(godot::MethodInfo("state_changed", godot::PropertyInfo(Variant::DICTIONARY, "change")));
    ADD_SIGNAL(godot::MethodInfo("closed", godot::PropertyInfo(Variant::STRING, "reason"), godot::PropertyInfo(Variant::NIL, "result")));
    ADD_SIGNAL(godot::MethodInfo("kicked"));
    ADD_SIGNAL(godot::MethodInfo("lost"));
    ADD_SIGNAL(godot::MethodInfo("failed", godot::PropertyInfo(Variant::STRING, "error")));
    ADD_SIGNAL(godot::MethodInfo("sync_spawned", godot::PropertyInfo(Variant::DICTIONARY, "object")));
    ADD_SIGNAL(godot::MethodInfo("sync_despawned", godot::PropertyInfo(Variant::INT, "object")));
    ADD_SIGNAL(godot::MethodInfo("sync_corrected", godot::PropertyInfo(Variant::DICTIONARY, "correction")));
    ADD_SIGNAL(godot::MethodInfo("sync_authority", godot::PropertyInfo(Variant::DICTIONARY, "authority")));
}
