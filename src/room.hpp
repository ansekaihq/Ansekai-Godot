#pragma once

#include "request.hpp"

#include <ansekai/ansekai.h>

#include <godot_cpp/classes/ref_counted.hpp>

class AnsekaiClient;

// A room this player joined, its events come as signals inside the poll of the client
//   room.state_changed.connect(func(change): ...)
//   room.input({"kind": "move", "at": position})
class AnsekaiRoom : public godot::RefCounted
{
    GDCLASS(AnsekaiRoom, godot::RefCounted)

public:
    void attach(AnsekaiClient *owner, uint64_t handle);

    // The client went away, the room answers nothing more
    void detach();

    static void on_event(void *user, const ansekai_room_event *event);

    int64_t get_handle() const;

    // A message the code of the room hears in ansekai.on("message"), done says when the room took it
    godot::Ref<AnsekaiRequest> send(const godot::Variant &message);

    // The same without waiting, for the inputs of every frame, false when the room is gone
    bool input(const godot::Variant &message);

    void leave();

    // Everything the code wrote with ansekai.room.state
    godot::Dictionary state() const;

    // The clock of the room, the moment others are drawn at, the round trip in seconds
    double time() const;
    double render_time(double delay) const;
    double ping() const;

    // websocket, webtransport, tcp or udp, empty for a room that is gone
    godot::String protocol() const;

    // True from joined until the room ends or this player leaves it, and once it ended
    bool is_joined() const;
    bool is_ended() const;

    // Synced objects, in the binary format of rooms only; places are on the axes of Godot, which are those of the server
    //   var made = await room.sync_spawn({"prefab": "res://hero.tscn", "shape": "capsule", "center": Vector3(0, 0.9, 0)}).done
    //   room.sync_move(made.body.object, hero.global_position, hero.global_basis.get_rotation_quaternion())
    godot::Ref<AnsekaiRequest> sync_spawn(const godot::Dictionary &options);
    godot::Ref<AnsekaiRequest> sync_despawn(int64_t object);

    // Where one of its objects is now, every frame even when it stands still, false for an object that isn't its own
    bool sync_move(int64_t object, const godot::Vector3 &position, const godot::Quaternion &rotation, const godot::Vector3 &velocity);

    // Where an object of another player was at a time of the room: {"position", "rotation", "velocity"}, empty before its first snapshot
    godot::Dictionary sync_sample(int64_t object, double time) const;

    // The objects of other players the room told of and that are still there, by their number, each as sync_spawned gave it
    godot::Dictionary sync_objects() const;

protected:
    static void _bind_methods();

private:
    ansekai_client *native() const;

    void end();

    AnsekaiClient *owner_ = nullptr;
    uint64_t handle_ = 0;
    bool joined_ = false;
    bool ended_ = false;
    godot::Dictionary others_;
};
